import Photos
import SwiftUI
import MemoriKit

/// Photos swiped left, waiting to be deleted. Tap selects; "Swipe to Restore" reviews them one by one.
struct TrashView: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(AlbumStore.self) private var albumStore

    @State private var selected: Set<String> = []
    @State private var isDeleting = false
    @State private var result: String?
    @State private var errorText: String?
    @State private var swipeMode = false
    @AppStorage(SettingKey.showFileSizes) private var showSizes = true

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 3)]

    private var selectedRecords: [ReviewRecord] { reviews.trash.filter { selected.contains($0.assetID) } }

    var body: some View {
        Group {
            if reviews.trash.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text(result ?? "Trash is empty").font(theme.headline(.title2).bold()).foregroundStyle(theme.text)
                    } icon: {
                        Image(systemName: result == nil ? "trash" : "sparkles").foregroundStyle(theme.secondary)
                    }
                } description: {
                    Text(result == nil ? "Swipe left to send photos here" : "Photos stay in Recently Deleted in the Photos app for 30 days")
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 3) {
                        ForEach(reviews.trash, id: \.assetID) { record in
                            TrashThumb(assetID: record.assetID, bytes: showSizes ? record.bytes : 0,
                                       isSelected: selected.contains(record.assetID))
                                .accessibilityElement()
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("trash.thumb")
                                .onTapGesture { toggle(record.assetID) }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) { bottomBar }
            }
        }
        .background { ThemeBackground() }
        .navigationTitle("Trash")
        .toolbar {
            if !reviews.trash.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button(selected.count == reviews.trash.count ? "Deselect All" : "Select All") {
                        selected = selected.count == reviews.trash.count ? [] : Set(reviews.trash.map(\.assetID))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { swipeMode = true } label: {
                        Label("Swipe to Restore", systemImage: "rectangle.stack")
                    }
                    .accessibilityIdentifier("trash.swipe")
                }
            }
        }
        .navigationDestination(isPresented: $swipeMode) { TrashSwipeView() }
        .alert("Couldn't Delete", isPresented: .constant(errorText != nil)) {
            Button("OK") { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .onChange(of: reviews.trash.map(\.assetID)) { _, ids in selected.formIntersection(ids) }
        .task {
            let ids = reviews.trash.map(\.assetID)
            reviews.pruneTrash(existing: library.existingIDs(among: ids))
            await reviews.measureMissingSizes()
        }
    }

    private func toggle(_ id: String) {
        Haptics.threshold()
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if selected.isEmpty {
                deleteButton(title: "Delete All \(reviews.trash.count)", records: reviews.trash, id: "trash.deleteAll")
            } else {
                HStack(spacing: 10) {
                    Button {
                        withAnimation {
                            for r in selectedRecords {
                                reviews.restore(r)
                                game.restoreFromTrash()
                            }
                            selected = []
                        }
                    } label: {
                        Text("Restore \(selected.count)").bold().frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.keepTint)
                    .accessibilityIdentifier("trash.restoreSelected")
                    deleteButton(title: "Delete \(selected.count)", records: selectedRecords, id: "trash.deleteSelected")
                }
            }
        }
        .padding()
        .background(theme.barBackground)
    }

    private func deleteButton(title: String, records: [ReviewRecord], id: String) -> some View {
        let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
        return Button {
            Task { await delete(records) }
        } label: {
            HStack {
                if isDeleting { ProgressView().tint(.white) }
                Text(title + (showSizes ? " · \(Bytes.format(bytes))" : "")).bold()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(theme.deleteTint)
        .disabled(isDeleting)
        .accessibilityIdentifier(id)
    }

    private func delete(_ records: [ReviewRecord]) async {
        isDeleting = true
        defer { isDeleting = false }
        // A video still being trimmed/compressed reads the original; wait, and skip any whose edit failed.
        let failedEdits = await EditJobs.shared.waitForEdits(of: records.map(\.assetID))
        let records = records.filter { !failedEdits.contains($0.assetID) }
        guard !records.isEmpty else { return }
        do {
            switch try await library.delete(ids: records.map(\.assetID)) {
            case .cancelled:
                return
            case .deleted:
                let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
                game.confirmDeletion(records)
                reviews.markDeleted(records)
                albumStore.forget(assets: records.map(\.assetID))
                selected = []
                Haptics.deleteConfirmed()
                result = "Freed \(Bytes.format(bytes))"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Go through the trash card by card, laid out like the delete deck:
/// left keeps the photo in the trash, right restores it.
struct TrashSwipeView: View {
    @Environment(ReviewStore.self) private var reviews
    @Environment(HistoryStore.self) private var seenHistory
    @Environment(GameStore.self) private var game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @State private var queue: [Card] = []
    @State private var total = 0
    @State private var flying: [FlyingCard] = []
    @State private var history: [(card: Card, decision: Decision)] = []
    /// The top card is being dragged, so the next one shows underneath.
    @State private var topDragging = false
    @State private var cardZoomed = false

    private var restored: Int { history.count { $0.decision == .keep } }
    private var keptInTrash: Int { history.count { $0.decision == .delete } }

    var body: some View {
        ZStack {
            ThemeBackground()
            VStack(spacing: 12) {
                SwipeHeader(
                    title: queue.first?.asset.creationDate.map { RelativeAge.label(for: $0) } ?? "RESTORE",
                    done: history.count, total: total,
                    canUndo: !history.isEmpty,
                    backID: "trashSwipe.back", undoID: "trashSwipe.undo",
                    onBack: { dismiss() }, onUndo: undo
                )

                if queue.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(theme.keepTint)
                        Text("Restored \(plural(restored, "photo"))").font(theme.headline(.title2).bold()).foregroundStyle(theme.text)
                        Text("\(plural(keptInTrash, "photo")) still in Trash").foregroundStyle(theme.secondary)
                        Button("Done") { dismiss() }.buttonStyle(.borderedProminent).padding(.top, 8)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ZStack {
                        ForEach(Array(queue.prefix(2).enumerated().reversed()), id: \.element.id) { i, card in
                            SwipeCardView(card: card, isTop: i == 0, labels: ("TRASH", "RESTORE"),
                                          allowsAlbum: false, allowsShare: false,
                                          onDragging: { d in withAnimation(.easeOut(duration: 0.2)) { topDragging = d } },
                                          onZooming: { cardZoomed = $0 }) {
                                decide($0.decision, from: $1, image: $2)
                            }
                                .scaleEffect(i == 0 ? 1 : 0.95)
                                // Full-bleed photos don't cover each other, so the next one only shows while the top is dragged.
                                .opacity(i == 0 || topDragging ? 1 : 0)
                                .transition(.identity)
                        }
                        ForEach(flying) { FlyingCardView(card: $0) }
                    }
                    .padding(.horizontal)
                    // A pinched photo grows over the bars.
                    .zIndex(cardZoomed ? 1 : 0)

                    TallyBar(
                        deleted: keptInTrash, kept: restored,
                        symbols: ("trash", "arrow.uturn.backward"),
                        ids: ("trashSwipe.keep", "trashSwipe.restore"),
                        labels: ("Keep in Trash", "Restore"),
                        countNames: ("in trash", "restored"),
                        onDelete: { decide(.delete) },
                        onKeep: { decide(.keep) }
                    )
                    .padding(.bottom, 4)
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        // The card on top counts as seen, for History (restored → Keep, left in Trash → Delete).
        .onChange(of: queue.first?.id, initial: true) { _, id in
            if let id { seenHistory.seen(id) }
        }
        .task {
            guard queue.isEmpty, history.isEmpty else { return }
            let ids = reviews.trash.map(\.assetID)
            let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            let byID = Dictionary(uniqueKeysWithValues: (0..<r.count).map { (r.object(at: $0).localIdentifier, r.object(at: $0)) })
            queue = ids.compactMap { byID[$0].map(Card.init) }
            total = queue.count
            ImagePipeline.shared.prefetch(queue.prefix(3).map(\.asset))
        }
    }

    /// `.keep` restores; `.delete` leaves the photo in the trash.
    private func decide(_ decision: Decision, from start: CGSize = .zero, image: UIImage? = nil) {
        guard let card = queue.first else { return }
        decision == .keep ? Haptics.keep() : Haptics.delete()
        let fly = FlyingCard(image: image ?? ImagePipeline.shared.cachedImage(for: card.asset), action: decision == .delete ? .delete : .keep, start: start,
                             asset: card.asset)
        flying.append(fly)
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            flying.removeAll { $0.id == fly.id }
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            queue.removeFirst()
            history.append((card, decision))
            if decision == .keep, let record = reviews.trash.first(where: { $0.assetID == card.id }) {
                reviews.restore(record)
                game.restoreFromTrash()
            }
        }
        ImagePipeline.shared.prefetch(queue.prefix(3).map(\.asset))
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        Haptics.undo()
        if last.decision == .keep,
           let record = try? reviews.record(for: last.card.id) {
            reviews.returnToTrash(record)
            game.flip(from: .keep)
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { queue.insert(last.card, at: 0) }
    }
}

private struct TrashThumb: View {
    @Environment(\.theme) private var theme
    let assetID: String
    let bytes: Int64
    let isSelected: Bool
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        theme.surface
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay { if isSelected { Color.black.opacity(0.25) } }
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(.white, isSelected ? theme.accent : .clear)
                    .shadow(radius: 2)
                    .padding(5)
            }
            .overlay(alignment: .bottomTrailing) {
                if bytes > 0 {
                    Text(Bytes.format(bytes))
                        .font(.caption2.bold())
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(4)
                }
            }
            .task(id: assetID) {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
                let side = 120 * scale
                for await img in ImagePipeline.shared.images(for: asset, thumbnail: CGSize(width: side, height: side)) {
                    image = img
                }
            }
    }
}
