import Photos
import SwiftUI
import MemoriKit

struct SwipeDeckView: View {
    let source: DeckSource
    let title: String
    /// A deck already built by the caller (the first-memory reveal shows its top photo), used instead of a new one.
    var preloaded: DeckModel? = nil

    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(PeopleScanner.self) private var people
    @Environment(EditJobs.self) private var edits
    @Environment(AlbumStore.self) private var albumStore
    @Environment(ToastCenter.self) private var toasts
    @Environment(OnboardingState.self) private var onboarding
    @Environment(SupporterStore.self) private var supporter
    @Environment(HistoryStore.self) private var history
    /// Focus mode (supporters): tap the photo to hide everything but it, on pure black, like the Photos app.
    @State private var focused = false
    /// "Tap anywhere to exit" shows for a moment after entering Focus.
    @State private var focusHint = false
    /// The coach mark on screen, if any (one at a time).
    @State private var coachTip: Tip?
    @State private var deck: DeckModel?
    /// The card swiped down, waiting in the album picker.
    @State private var albumCard: Card?
    /// How the picker ended; nil when it was cancelled or dismissed (the card comes back).
    @State private var albumOutcome: AlbumOutcome?
    /// Photos filed from this deck, which undo takes back out of their album.
    @State private var filedHere: Set<String> = []
    /// Cards hidden from the Info sheet this session, so undo can unhide them.
    @State private var hiddenHere: Set<String> = []
    @AppStorage(SettingKey.showFileSizes) private var showSizes = true
    @AppStorage(SettingKey.trashAbovePhoto) private var trashAbovePhoto = false
    @State private var flying: [FlyingCard] = []
    /// The top card is being dragged, so the next one shows underneath.
    @State private var topDragging = false
    @State private var cardZoomed = false
    /// The top card was swiped up; the bar opens the share sheet for it.
    @State private var shareRequest: Card?
    @State private var phase: Phase = .swiping
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    enum Phase: Equatable {
        case swiping, review, result(DeckResult)
    }

    enum AlbumOutcome {
        case filed(String), failed(String)
    }

    var body: some View {
        Group {
            if let deck {
                switch phase {
                case .swiping:
                    content(deck)
                case .review:
                    DeckReviewView(
                        records: deck.sessionRecords,
                        onConfirmed: { result in phase = .result(result) },
                        onLater: { dismiss() }
                    )
                case .result(let result):
                    DeckResultView(title: title, result: result, onClose: { dismiss() },
                                   redo: redoTarget, onRedo: restart)
                }
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(phase == .review ? .visible : .hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(focused)
        .persistentSystemOverlays(focused ? .hidden : .automatic)
        .onChange(of: deck?.isFinished) { _, finished in
            if finished == true { setFocus(false) }
            // While the album picker is up the last card may still come back.
            if finished == true, albumCard == nil { finish() }
        }
        // Whatever reaches the top of the deck counts as seen (swiped or not), for History.
        .onChange(of: deck?.cards.first?.id, initial: true) { _, id in
            if let id { history.seen(id) }
        }
        .onChange(of: albumCard?.id) { _, id in
            // A sheet over the deck ends any drag; don't leave the next card showing behind the top one.
            if id != nil { topDragging = false }
        }
        .sheet(item: $albumCard, onDismiss: albumPickerClosed) { card in
            AlbumPickerSheet(
                asset: card.asset,
                onFiled: { album in
                    filedHere.insert(card.id)
                    albumOutcome = .filed(album.title)
                },
                onFailed: { album in albumOutcome = .failed(album.title) }
            )
        }
        .task {
            Haptics.prepare()
            if deck == nil, let preloaded { deck = preloaded }
            if deck == nil { await makeDeck() }
            raiseTip(after: .deckOpened(supporter: supporter.isSupporter))
        }
        .onAppear { edits.inlineHosts += 1 }
        .onDisappear {
            edits.inlineHosts -= 1
            reviews.save()
            // Leaving after a session (finished or not) points at the other ways into the library, on Home.
            if deck?.sessionRecords.isEmpty == false, let tip = onboarding.tip(after: .deckEnded) {
                onboarding.queueForHome(tip)
            }
        }
    }

    private func makeDeck() async {
        var ids = people.ids(for: source)
        if case .lab(let query) = source {
            ids = await library.labIDs(query: query, traits: people.traits, reviewed: reviews.reviewed)
        }
        deck = await DeckModel.make(source: source, library: library, reviews: reviews, game: game, analyzedIDs: ids)
    }

    /// Tap on the category name flips newest ↔ oldest (chronological categories only).
    private func toggleSort() {
        guard source.isChronological, let deck else { return }
        source.ascending.toggle()
        Haptics.threshold() // the header arrow shows the new direction
        Task {
            let old = deck.cards
            await deck.reorder()
            // Animate the swap to the new first card.
            if old != deck.cards { withAnimation(.snappy) {} }
        }
    }

    /// Random and Lab have no fixed set of photos to redo.
    private var redoTarget: RedoTarget? {
        switch source {
        case .random, .lab: nil
        default: .deck(source)
        }
    }

    /// After Redo on a finished screen: start this category over.
    private func restart() {
        phase = .swiping
        deck = nil
        Task { await makeDeck() }
    }

    /// Back button: review what was swiped first, if anything is waiting to be deleted.
    private func leave() {
        if phase == .swiping, deck?.hasPendingDeletes == true {
            withAnimation { phase = .review }
        } else {
            dismiss()
        }
    }

    private func finish() {
        guard let deck, phase == .swiping, !deck.sessionRecords.isEmpty else { return }
        if deck.hasPendingDeletes {
            withAnimation { phase = .review }
        } else {
            phase = .result(DeckResult(bytesFreed: 0, kept: deck.sessionKept, deleted: 0))
        }
    }

    /// Shaking the phone undoes the last swipe, like the header button, while nothing covers the deck.
    private func shakeUndo() {
        guard phase == .swiping, albumCard == nil, deck?.canUndo == true, !Shake.isCovered else { return }
        undo()
    }

    private func undo() {
        guard let deck else { return }
        Haptics.undo()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { deck.undo() }
        // An undone album swipe also takes the photo back out of the album.
        if let id = deck.cards.first?.id, filedHere.contains(id), albumStore.isFiled(id) {
            filedHere.remove(id)
            Task {
                if await !albumStore.unfile(asset: id) { toasts.show("Couldn't take it out of the album") }
            }
        }
        // An undone Hide brings the photo back out of the Hidden album.
        // If unhiding fails (or is declined) the photo is still hidden and can't be deleted from here
        // (hidden assets can't be fetched), so it leaves the deck again as a keep.
        if let card = deck.cards.first, hiddenHere.contains(card.id) {
            Task {
                do {
                    try await PhotoLibraryService.setHidden(card.asset, false)
                    hiddenHere.remove(card.id)
                } catch {
                    if !Self.isUserCancel(error) { toasts.show("Couldn't unhide it") }
                    if deck.cards.first?.id == card.id { decide(deck, .keep) }
                }
            }
        }
    }

    /// "Don't Allow" on the system Photos prompt (matched like the delete path does).
    private static func isUserCancel(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == PHPhotosErrorDomain && e.code == PHPhotosError.userCancelled.rawValue
    }

    /// Hides the top card in Photos (Hidden album), then moves on as a keep. iOS asks the user first
    /// ("Allow Memori to hide this video?"), so the card only leaves once they said Hide; Don't Allow does nothing.
    private func hide(_ deck: DeckModel) {
        guard let card = deck.cards.first else { return }
        let id = card.id
        Task {
            do {
                try await PhotoLibraryService.setHidden(card.asset, true)
            } catch {
                if !Self.isUserCancel(error) { toasts.show("Couldn't hide it") }
                return
            }
            hiddenHere.insert(id)
            if deck.cards.first?.id == id { decide(deck, .keep) }
            toasts.show("Hidden")
        }
    }

    /// Runs once however the picker closed (pick, Cancel, or dragged down), so the card is restored at most once.
    private func albumPickerClosed() {
        guard let deck else { return }
        let outcome = albumOutcome
        albumOutcome = nil
        switch outcome {
        case .filed(let title):
            toasts.show("Added to \(title)")
            if deck.isFinished { finish() }
        case .failed(let title):
            toasts.show("Couldn't add to \(title)")
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { deck.undo() }
        case nil:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { deck.undo() }
        }
    }

    @ViewBuilder
    private func content(_ deck: DeckModel) -> some View {
        ZStack {
            if focused { Color.black.ignoresSafeArea() } else { ThemeBackground() }
            VStack(spacing: 12) {
                if !focused {
                DeckTopBar(deck: deck, category: title, sortAscending: source.isChronological ? source.ascending : nil,
                           onToggleSort: toggleSort, onBack: leave, onUndo: undo, showsSize: showSizes && !trashAbovePhoto,
                           redo: deck.isFinished && deck.total > 0 ? redoTarget : nil, onRedo: restart)
                }
                if deck.isFinished {
                    DeckSummaryView(deck: deck, redo: redoTarget, title: title, onRestart: restart)
                        .frame(maxHeight: .infinity)
                } else {
                    if !focused, !edits.jobs.isEmpty || (showSizes && trashAbovePhoto) {
                        SessionBar(trash: showSizes && trashAbovePhoto ? DeckTopBar.trashPill(deck, onTap: leave) : nil)
                            .padding(.horizontal)
                    }
                    ZStack {
                        ForEach(Array(deck.cards.prefix(2).enumerated().reversed()), id: \.element.id) { i, card in
                            SwipeCardView(card: card, isTop: i == 0,
                                          onDragging: { d in withAnimation(.easeOut(duration: 0.2)) { topDragging = d } },
                                          onShare: { if albumCard == nil { shareRequest = card } },
                                          onTap: supporter.isSupporter ? { setFocus(!focused) } : nil,
                                          chromeHidden: focused,
                                          onZooming: { cardZoomed = $0 }) {
                                decide(deck, $0, from: $1, image: $2)
                            }
                            .scaleEffect(i == 0 ? 1 : 0.95)
                            // Full-bleed photos don't cover each other, so the next one only shows while the top is dragged.
                            .opacity(i == 0 || topDragging ? 1 : 0)
                            .transition(.identity)
                        }
                        ForEach(flying) { FlyingCardView(card: $0) }
                    }
                    .coachAnchor(.swipeDownAlbum, .focus)
                    // A pinched photo grows over the bars.
                    .zIndex(cardZoomed ? 1 : 0)
                    .ignoresSafeArea(edges: focused ? .all : [])

                    if !focused {
                    DeckActionBar(
                        card: deck.cards.first,
                        onDelete: { decide(deck, .delete) },
                        onKeep: { decide(deck, .keep) },
                        onAlbum: { decide(deck, .album) },
                        onEditStarted: { decide(deck, .delete) },
                        onHide: { hide(deck) },
                        shareRequest: $shareRequest
                    )
                    .padding(.bottom, 4)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if focusHint {
                    Text("Tap anywhere to exit Focus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.white.opacity(0.14), in: Capsule())
                        .padding(.bottom, 40)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("focus.hint")
                }
            }
            .coachMarks(coachTip) { tip in
                onboarding.markSeen(tip)
                if coachTip == tip { coachTip = nil }
            }
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "debugShakeButton") {
                // UI tests can't shake the simulator; this posts the same notification a real shake does.
                Button("Shake") { NotificationCenter.default.post(name: .deviceDidShake, object: nil) }
                    .font(.caption)
                    .accessibilityIdentifier("debug.shake")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.leading, 8)
            }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in shakeUndo() }
    }

    private func setFocus(_ on: Bool) {
        guard on != focused else { return }
        withAnimation(.easeInOut(duration: 0.25)) { focused = on }
        if on {
            if coachTip == .focus { onboarding.markSeen(.focus); coachTip = nil }
            withAnimation(.easeIn(duration: 0.2)) { focusHint = true }
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                withAnimation(.easeOut(duration: 0.4)) { focusHint = false }
            }
        } else {
            focusHint = false
        }
    }

    /// Shows the tip for this event unless one is already up.
    private func raiseTip(after event: TipEvent) {
        guard coachTip == nil, let tip = onboarding.tip(after: event) else { return }
        coachTip = tip
    }

    private func decide(_ deck: DeckModel, _ action: SwipeAction, from start: CGSize = .zero, image: UIImage? = nil) {
        guard let top = deck.cards.first, albumCard == nil else { return }
        // A swipe means they've moved on: the tip on screen goes (and counts as seen).
        if let tip = coachTip { onboarding.markSeen(tip); coachTip = nil }
        action == .delete ? Haptics.delete() : Haptics.keep()
        let fly = FlyingCard(image: image ?? topImage(deck), action: action, start: start, asset: top.asset)
        flying.append(fly)
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            flying.removeAll { $0.id == fly.id }
        }
        withAnimation(theme.cardEntry) {
            // Filing into an album counts as a keep; the picker's cancel undoes it.
            deck.swipe(action.decision)
        }
        if action == .album {
            albumOutcome = nil
            albumCard = top
            // They found it on their own.
            if !onboarding.seen.contains(.swipeDownAlbum) { onboarding.markSeen(.swipeDownAlbum) }
        }
        raiseTip(after: .swiped(total: deck.sessionRecords.count))
        if action == .delete { raiseTip(after: .deleted) }
    }

    /// Button taps don't carry the card's image, so grab it from the cache synchronously-ish.
    private func topImage(_ deck: DeckModel) -> UIImage? {
        guard let card = deck.cards.first else { return nil }
        return ImagePipeline.shared.cachedImage(for: card.asset)
    }
}

private struct DeckTopBar: View {
    let deck: DeckModel
    let category: String
    /// nil = this category has no date order to flip.
    let sortAscending: Bool?
    let onToggleSort: () -> Void
    let onBack: () -> Void
    let onUndo: () -> Void
    /// Show this session's trash size in the subtitle line (Settings → Show file sizes).
    let showsSize: Bool
    var redo: RedoTarget? = nil
    var onRedo: () -> Void = {}

    var body: some View {
        SwipeHeader(
            title: deck.cards.first?.asset.creationDate.map { RelativeAge.label(for: $0) } ?? category,
            done: deck.done, total: deck.total,
            canUndo: deck.canUndo,
            category: category, sortAscending: sortAscending, onToggleSort: onToggleSort,
            onBack: onBack, onUndo: onUndo,
            accessory: redo.map { AnyView(RedoButton(target: $0, title: category, onDone: onRedo) { SwipeHeader.circleIcon($0) }.buttonStyle(.plain)) },
            date: deck.cards.first?.asset.creationDate,
            counts: (deck.sessionDeleted, deck.sessionKept),
            // Same as the back button: open the delete review.
            trash: showsSize && !deck.isFinished ? Self.trashPill(deck, onTap: onBack) : nil
        )
    }

    static func trashPill(_ deck: DeckModel, onTap: @escaping () -> Void) -> SwipeHeader.TrashPill {
        .init(bytes: deck.sessionDeletedBytes, enabled: deck.hasPendingDeletes, onTap: onTap)
    }
}

private struct DeckSummaryView: View {
    let deck: DeckModel
    let redo: RedoTarget?
    let title: String
    let onRestart: () -> Void
    @Environment(ReviewStore.self) private var reviews
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72)).foregroundStyle(theme.keepTint)
                .symbolEffect(.bounce, options: .repeat(2))
            Text(deck.total == 0 ? "Nothing here" : "All cleared!")
                .font(theme.headline(.largeTitle).bold())
                .foregroundStyle(theme.text)
            if deck.sessionKept + deck.sessionDeleted > 0 {
                HStack(spacing: 24) {
                    stat("\(deck.sessionDeleted)", "deleted")
                    stat("\(deck.sessionKept)", "kept")
                }
            }
            if !reviews.trash.isEmpty {
                Text("\(plural(reviews.trash.count, "photo")) waiting in Trash (\(Bytes.format(reviews.trashBytes)))")
                    .font(.subheadline).foregroundStyle(theme.secondary)
            }
            Button("Return Home") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack {
            Text(value).font(theme.headline(.title).bold().monospacedDigit()).foregroundStyle(theme.text)
            Text(label).font(.caption).foregroundStyle(theme.secondary)
        }
    }
}
