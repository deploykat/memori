import Photos
import MemoriKit

struct Card: Identifiable, Equatable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

/// One swipe session over a deck source.
@Observable
final class DeckModel {
    let source: DeckSource
    private var fetch: PHFetchResult<PHAsset>
    private var queue: DeckQueue
    private let analyzedIDs: [String]
    private let library: PhotoLibraryService
    private let reviews: ReviewStore
    private let game: GameStore

    /// Upcoming cards; `cards[0]` is on top.
    private(set) var cards: [Card] = []
    private var history: [(card: Card, record: ReviewRecord)] = []
    /// Every decision made in this session, for the end-of-deck review.
    private(set) var sessionRecords: [ReviewRecord] = []
    private(set) var lastDirection: Decision = .keep

    var sessionKept: Int { sessionRecords.count { $0.decision == .keep } }
    var sessionDeleted: Int { sessionRecords.count { $0.decision == .delete } }
    var sessionDeletedBytes: Int64 { sessionRecords.filter { $0.decision == .delete }.reduce(0) { $0 + $1.bytes } }

    let total: Int
    /// Photos in this deck already decided (including before this session).
    private(set) var done = 0
    var percent: Int { total == 0 ? 100 : done * 100 / total }

    private static let bufferSize = 5
    private static let prefetchCount = 3

    /// Builds the deck in the background (the caller shows a spinner meanwhile).
    static func make(source: DeckSource, library: PhotoLibraryService, reviews: ReviewStore, game: GameStore, analyzedIDs: [String] = []) async -> DeckModel {
        let prepared = await library.prepareDeck(for: source, analyzedIDs: analyzedIDs, reviewed: reviews.skippedIDs(for: source), count: bufferSize)
        return DeckModel(source: source, prepared: prepared, library: library, reviews: reviews, game: game, analyzedIDs: analyzedIDs)
    }

    private init(source: DeckSource, prepared: PhotoLibraryService.PreparedDeck, library: PhotoLibraryService, reviews: ReviewStore, game: GameStore, analyzedIDs: [String]) {
        self.source = source
        self.library = library
        self.reviews = reviews
        self.game = game
        self.analyzedIDs = analyzedIDs
        fetch = prepared.fetch
        queue = prepared.queue
        total = prepared.fetch.count
        cards = prepared.first.map(Card.init)
        refill()
        countAlreadyDone()
    }

    private func countAlreadyDone() {
        nonisolated(unsafe) let fetch = fetch
        let reviewed = reviews.skippedIDs(for: source)
        Task {
            let already = await Self.countReviewed(fetch, reviewed)
            done += already
        }
    }

    @concurrent
    private nonisolated static func countReviewed(_ fetch: PHFetchResult<PHAsset>, _ reviewed: Set<String>) async -> Int {
        var n = 0
        for i in 0..<fetch.count where reviewed.contains(fetch.object(at: i).localIdentifier) { n += 1 }
        return n
    }

    var isFinished: Bool { cards.isEmpty && queue.isExhausted }
    var hasPendingDeletes: Bool { sessionRecords.contains { $0.decision == .delete && $0.deletedAt == nil } }
    var canUndo: Bool { !history.isEmpty }

    func swipe(_ decision: Decision) {
        Perf.measure("deck.swipe") { swipeNow(decision) }
    }

    private func swipeNow(_ decision: Decision) {
        guard !cards.isEmpty else { return }
        let card = cards.removeFirst()
        lastDirection = decision
        let record = reviews.record(card.asset, decision: decision)
        history.append((card, record))
        sessionRecords.append(record)
        done += 1
        if history.count > 50 { history.removeFirst() }

        game.swipe(decision, mode: source.mode, photoYear: GameStore.photoYear(for: card.asset.creationDate))

        refill()
        if isFinished { finished() }
    }

    func undo() {
        guard let last = history.popLast() else { return }
        reviews.undo(last.record)
        sessionRecords.removeAll { $0 === last.record }
        done -= 1
        game.undo(last.record.decision)
        cards.insert(last.card, at: 0)
        prefetch()
    }

    /// Rebuilds the queue after the sort direction changed; this session's decisions are kept.
    func reorder() async {
        let prepared = await library.prepareDeck(for: source, analyzedIDs: analyzedIDs, reviewed: reviews.skippedIDs(for: source), count: Self.bufferSize)
        fetch = prepared.fetch
        queue = prepared.queue
        cards = prepared.first.map(Card.init)
        refill()
    }

    private func refill() {
        let need = Self.bufferSize - cards.count
        if need > 0 {
            let inDeck = Set(cards.map(\.id))
            let reviewed = reviews.skippedIDs(for: source)
            let fetch = fetch
            let entries = queue.next(need, id: { fetch.object(at: $0).localIdentifier }, skip: { reviewed.contains($0) || inDeck.contains($0) })
            cards += entries.map { Card(asset: fetch.object(at: $0.index)) }
        }
        prefetch()
    }

    private func prefetch() {
        ImagePipeline.shared.prefetch(cards.prefix(Self.prefetchCount).map(\.asset))
    }

    private func finished() {
        reviews.save()
        if case .month(let key) = source {
            game.monthCleared(key)
            if MonthIndex.isYearCleared(key.year, buckets: library.months, reviewed: reviews.reviewed) {
                game.yearCleared(key.year)
            }
        }
    }
}
