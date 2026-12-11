import Photos
import SwiftUI
import MemoriKit

/// Which kind of photo groups the group screen resolves.
enum GroupKind: Hashable {
    case similar, bursts

    var title: String {
        switch self {
        case .similar: "Similar"
        case .bursts: "Bursts"
        }
    }
    var mode: DeckMode {
        switch self {
        case .similar: .similar
        case .bursts: .bursts
        }
    }
    /// Groups stored by the analysis pass (Similar), as opposed to iPhone bursts.
    var isScanned: Bool { self != .bursts }
}

/// One group to resolve, regardless of where it came from.
struct GroupItem: Equatable {
    let id: String
    let assetIDs: [String]
    /// Frames pre-marked as the best (burst picks); falls back to BestPicker.
    let preferred: Set<String>
}

/// Resolve one group at a time (similar shots or bursts): ★ = keep, ✕ = delete.
/// Swipe left applies, swipe right keeps all.
struct GroupResolveView: View {
    @Environment(HistoryStore.self) private var seenHistory
    @Environment(\.theme) private var theme
    let kind: GroupKind
    @Environment(SimilarScanner.self) private var scanner
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game

    @State private var current: GroupState?
    @State private var history: [(group: GroupItem, records: [ReviewRecord])] = []
    /// GestureState resets by itself if the drag is cancelled (e.g. by a long-press preview),
    /// so the grid can't get stuck shifted.
    @GestureState private var drag: CGFloat = 0
    @State private var resolvedThisSession = 0
    @State private var skipped: Set<String> = []
    @State private var phase: Phase = .resolving
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable {
        case resolving, review, result(DeckResult)
    }

    /// Every decision made in this visit, for the confirm-before-delete review.
    private var sessionRecords: [ReviewRecord] { history.flatMap(\.records) }
    private var hasPendingDeletes: Bool { sessionRecords.contains { $0.decision == .delete && $0.deletedAt == nil } }

    struct GroupState {
        let item: GroupItem
        let assets: [PHAsset]
        var keep: Set<String>
    }

    private var pending: [GroupItem] { allPending.filter { !skipped.contains($0.id) } }

    private var allPending: [GroupItem] {
        switch kind {
        case .similar:
            scanner.pending(reviewed: reviews.reviewed)
                .map { GroupItem(id: Self.key($0), assetIDs: $0.assetIDs, preferred: []) }
        case .bursts:
            library.bursts
                .filter { $0.assetIDs.count(where: { !reviews.reviewed.contains($0) }) >= 2 }
                .map { GroupItem(id: $0.id, assetIDs: $0.assetIDs, preferred: $0.picks) }
        }
    }

    private var isScanning: Bool { kind.isScanned ? scanner.isScanning : library.isIndexing }
    private var scanProgress: Double { kind.isScanned ? scanner.progress : 0 }

    private static func key(_ record: DuplicateGroupRecord) -> String { String(describing: record.persistentModelID) }

    private func record(for item: GroupItem) -> DuplicateGroupRecord? {
        kind.isScanned ? scanner.groups.first { Self.key($0) == item.id } : nil
    }

    private func resolve(_ item: GroupItem) {
        if let r = record(for: item) { scanner.markResolved(r) }
    }

    var body: some View {
        Group {
            switch phase {
            case .resolving:
                resolving
            case .review:
                DeckReviewView(records: sessionRecords,
                               onConfirmed: { phase = .result($0) },
                               onLater: { dismiss() })
            case .result(let result):
                DeckResultView(title: kind.title, result: result, onClose: { dismiss() },
                               redo: .group(kind), onRedo: restart)
            }
        }
        .navigationBarBackButtonHidden(phase != .resolving || hasPendingDeletes)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if phase == .resolving && hasPendingDeletes {
                ToolbarItem(placement: .topBarLeading) {
                    Button { withAnimation { phase = .review } } label: { Image(systemName: "chevron.left") }
                        .accessibilityIdentifier("groups.back")
                }
            }
        }
    }

    private var resolving: some View {
        VStack(spacing: 12) {
            if let current {
                header(current)
                grid(current)
                    .offset(x: drag)
                    .rotationEffect(.degrees(Double(drag) / 40))
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: drag)
                    .gesture(swipe)
                bottomBar(current)
            } else if isScanning {
                ProgressView(value: scanProgress) { Text("Scanning… \(Int(scanProgress * 100))%") }
                    .padding(40)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No \(kind.title) Left").font(theme.headline(.title2).bold()).foregroundStyle(theme.text)
                    } icon: {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(theme.keepTint)
                    }
                } description: {
                    Text(resolvedThisSession > 0 ? "Cleared \(plural(resolvedThisSession, "group"))" : "Nothing to clean up here")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackground() }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if current == nil && !isScanning {
                ToolbarItem(placement: .topBarTrailing) {
                    RedoButton(target: .group(kind), title: kind.title, onDone: restart) { Image(systemName: $0) }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { undo() } label: { Image(systemName: "arrow.counterclockwise") }
                    .disabled(history.isEmpty)
            }
        }
        .task { loadNext() }
        .onChange(of: scanner.groups.count) { if current == nil { loadNext() } }
        .onChange(of: library.bursts.count) { if current == nil { loadNext() } }
    }

    private func header(_ g: GroupState) -> some View {
        VStack(spacing: 2) {
            Text(kind == .bursts ? "\(g.assets.count) burst shots" : "\(g.assets.count) similar photos")
                .font(theme.headline(.headline).bold()).foregroundStyle(theme.text)
            Text("\(plural(pending.count, "group")) left\(isScanning ? " · scanning" : "")")
                .font(.caption.monospacedDigit()).foregroundStyle(theme.secondary)
        }
    }

    private func grid(_ g: GroupState) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(g.assets, id: \.localIdentifier) { asset in
                    let keep = g.keep.contains(asset.localIdentifier)
                    GroupTile(asset: asset, keep: keep)
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("dup.tile")
                        .onTapGesture { toggle(asset, keep: keep) }
                        // Press and hold for a large preview.
                        .contextMenu {
                            Button(keep ? "Delete This One" : "Keep This One",
                                   systemImage: keep ? "xmark" : "star.fill") { toggle(asset, keep: keep) }
                        } preview: {
                            LargePreview(asset: asset)
                        }
                }
            }
            .padding(.horizontal)
        }
    }

    private func toggle(_ asset: PHAsset, keep: Bool) {
        Haptics.threshold()
        if keep { current?.keep.remove(asset.localIdentifier) } else { current?.keep.insert(asset.localIdentifier) }
    }

    private func bottomBar(_ g: GroupState) -> some View {
        let deleteCount = g.assets.count - g.keep.count
        return HStack {
            Button { apply(keepAll: false) } label: {
                VStack(spacing: 0) {
                    Text("DELETE").font(theme.headline(.largeTitle).weight(.heavy))
                    Text(plural(deleteCount, "photo")).font(.caption)
                }
                .foregroundStyle(theme.deleteTint)
            }
            .disabled(deleteCount == 0)
            Spacer()
            Button { apply(keepAll: true) } label: {
                VStack(spacing: 0) {
                    Text("KEEP").font(theme.headline(.largeTitle).weight(.heavy))
                    Text("all").font(.caption)
                }
                .foregroundStyle(theme.keepTint)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($drag) { v, state, _ in state = v.translation.width }
            .onEnded { v in
                if v.translation.width < -110 {
                    apply(keepAll: false)
                } else if v.translation.width > 110 {
                    apply(keepAll: true)
                }
            }
    }

    private func apply(keepAll: Bool) {
        guard let g = current else { return }
        if !keepAll && g.keep.count == g.assets.count { return }
        var records: [ReviewRecord] = []
        for asset in g.assets where !reviews.reviewed.contains(asset.localIdentifier) {
            let decision: Decision = keepAll || g.keep.contains(asset.localIdentifier) ? .keep : .delete
            records.append(reviews.record(asset, decision: decision))
            game.swipe(decision, mode: kind.mode, photoYear: GameStore.photoYear(for: asset.creationDate))
        }
        keepAll ? Haptics.keep() : Haptics.delete()
        // Counts toward the "Twin Finder" achievement (it was earned on Duplicates before they were removed).
        if kind == .similar { game.resolveDuplicateGroup() }
        resolve(g.item)
        history.append((g.item, records))
        resolvedThisSession += 1
        withAnimation(.snappy) { loadNext() }
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        Haptics.undo()
        for r in last.records {
            game.undo(r.decision)
            reviews.undo(r)
        }
        if let r = record(for: last.group) { scanner.unresolve(r) }
        resolvedThisSession -= 1
        withAnimation(.snappy) { load(last.group) }
    }

    /// After Redo: start over from the first group.
    private func restart() {
        phase = .resolving
        history = []
        skipped = []
        resolvedThisSession = 0
        loadNext()
    }

    private func loadNext() {
        if let next = pending.first {
            load(next)
        } else {
            current = nil
            // All groups handled: confirm what was marked for deletion, like other decks.
            if !isScanning, hasPendingDeletes, phase == .resolving {
                withAnimation { phase = .review }
            }
        }
    }

    private func load(_ item: GroupItem) {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: item.assetIDs, options: nil)
        let assets = (0..<r.count).map { r.object(at: $0) }
            .filter { !reviews.reviewed.contains($0.localIdentifier) }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        guard assets.count >= 2 else {
            resolve(item)
            skipped.insert(item.id) // e.g. frames deleted elsewhere; don't loop on it
            loadNext()
            return
        }
        let candidates = assets.map {
            BestPicker.Candidate(id: $0.localIdentifier, isFavorite: $0.isFavorite, pixels: $0.pixelWidth * $0.pixelHeight, bytes: 0, date: $0.creationDate ?? .distantPast)
        }
        // Burst picks (iPhone's or the user's) win; otherwise the best-looking frame.
        let picks = item.preferred.intersection(assets.map(\.localIdentifier))
        let keep = picks.isEmpty ? Set([BestPicker.best(candidates)].compactMap { $0 }) : picks
        current = GroupState(item: item, assets: assets, keep: keep)
        // Every photo of the group is on screen now: History, oldest first so the list reads newest first.
        for asset in assets { seenHistory.seen(asset.localIdentifier) }
    }
}

private struct GroupTile: View {
    let asset: PHAsset
    let keep: Bool
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale
    @Environment(\.theme) private var theme

    var body: some View {
        theme.surface
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(keep ? theme.keepTint : theme.deleteTint, lineWidth: 4)
            }
            .overlay(alignment: .topLeading) {
                Label(keep ? "KEEP" : "DEL", systemImage: keep ? "star.fill" : "xmark")
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(keep ? theme.keepTint : theme.deleteTint, in: Capsule())
                    .foregroundStyle(.white)
                    .padding(8)
            }
            .opacity(keep ? 1 : 0.75)
            .animation(.snappy, value: keep)
            .task(id: asset.localIdentifier) {
                let side = 220 * scale
                for await img in ImagePipeline.shared.images(for: asset, thumbnail: CGSize(width: side, height: side * 4 / 3)) {
                    image = img
                }
            }
    }
}

/// Full-size image shown while pressing and holding a group tile.
private struct LargePreview: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        let ratio = CGFloat(max(asset.pixelWidth, 1)) / CGFloat(max(asset.pixelHeight, 1))
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(idealWidth: 400)
        .task {
            for await img in ImagePipeline.shared.images(for: asset) { image = img }
        }
    }
}
