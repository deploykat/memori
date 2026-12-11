import Foundation
import MemoriKit
import SwiftData

/// Every photo shown on top of a deck, newest first (last `SeenHistory.limit`), so one swiped past can be found again.
/// Saved as JSON in UserDefaults. Backed up with iCloud Photos ids (see `BackupService`), so it restores on another phone.
@Observable
final class HistoryStore {
    private(set) var history: SeenHistory

    static let key = "memori.seenHistory"

    private let defaults: UserDefaults

    init(context: ModelContext, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if defaults.bool(forKey: "debugResetData") { defaults.removeObject(forKey: Self.key) }
        #endif
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(SeenHistory.self, from: data) {
            history = saved
        } else {
            // First launch with History: start from the latest swipes, so photos passed before the update are there too.
            history = SeenHistory(ids: Self.latestSwiped(context))
            save()
        }
    }

    var ids: [String] { history.ids }

    func seen(_ id: String) {
        guard history.ids.first != id else { return }
        history.push(id)
        save()
    }

    /// Restore: entries from a backup go after what's already here.
    func merge(restored ids: [String]) {
        history = SeenHistory(ids: history.ids + ids)
        save()
    }

    func clear() {
        history.clear()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Self.key) }
    }

    private static func latestSwiped(_ context: ModelContext) -> [String] {
        var d = FetchDescriptor<ReviewRecord>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        d.fetchLimit = SeenHistory.limit
        return ((try? context.fetch(d)) ?? []).map(\.assetID)
    }
}
