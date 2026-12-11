import Photos
import SwiftUI
import MemoriKit

/// Photos seen in decks, newest first, split into Keep and Delete. Tap one to look at it again.
/// Delete lists what waits in the app's Trash; photos already deleted from the library can't be fetched
/// (PhotoKit has no access to Recently Deleted), so they drop out.
struct HistoryView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(ReviewStore.self) private var reviews
    @Environment(\.theme) private var theme

    enum Side: String, CaseIterable, Identifiable {
        case keep = "Keep", delete = "Delete"
        var id: String { rawValue }
    }

    @State private var side: Side = .keep
    @State private var assets: [PHAsset] = []
    @State private var loaded = false
    @State private var opened: HistoryOpen?
    @State private var confirmClear = false

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 3)]

    private var emptyTitle: String {
        if history.ids.isEmpty { return "No history yet" }
        return side == .keep ? "No kept photos" : "No deleted photos"
    }

    var body: some View {
        VStack(spacing: 0) {
            if !history.ids.isEmpty {
                Picker("Side", selection: $side) {
                    ForEach(Side.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .accessibilityIdentifier("history.side")
            }
            if loaded && assets.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text(emptyTitle).font(theme.headline(.title2).bold()).foregroundStyle(theme.text)
                    } icon: {
                        Image(systemName: side == .delete && !history.ids.isEmpty ? "trash" : "eye")
                            .foregroundStyle(theme.secondary)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 3) {
                        ForEach(Array(assets.enumerated()), id: \.element.localIdentifier) { i, asset in
                            HistoryThumb(asset: asset)
                                .accessibilityElement()
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("history.thumb")
                                .onTapGesture { opened = HistoryOpen(index: i) }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background { ThemeBackground() }
        .navigationTitle("History")
        .toolbar {
            if !history.ids.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear", role: .destructive) { confirmClear = true }
                        .accessibilityIdentifier("history.clear")
                }
            }
        }
        .confirmationDialog("Clear History?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) {
                withAnimation { history.clear() }
            }
            .accessibilityIdentifier("history.clearConfirm")
        }
        .fullScreenCover(item: $opened) { open in
            HistoryViewer(assets: assets, start: open.index)
        }
        .task(id: LoadKey(ids: history.ids, trash: reviews.trash.map(\.assetID), side: side)) { load() }
    }

    /// Photos deleted or hidden since are skipped (still listed in the store; they just can't be fetched).
    private func load() {
        let parts = history.history.split(deleted: Set(reviews.trash.map(\.assetID)))
        let ids = side == .keep ? parts.keep : parts.delete
        let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var byID: [String: PHAsset] = [:]
        for i in 0..<r.count { byID[r.object(at: i).localIdentifier] = r.object(at: i) }
        assets = ids.compactMap { byID[$0] }
        loaded = true
    }
}

private struct LoadKey: Equatable {
    let ids: [String]
    let trash: [String]
    let side: HistoryView.Side
}

private struct HistoryOpen: Identifiable {
    let index: Int
    var id: Int { index }
}

private struct HistoryThumb: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale
    @Environment(\.theme) private var theme

    var body: some View {
        theme.surface
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if asset.mediaType == .video {
                    Image(systemName: "play.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .task(id: asset.localIdentifier) {
                let side = 120 * scale
                for await img in ImagePipeline.shared.images(for: asset, thumbnail: CGSize(width: side, height: side)) {
                    image = img
                }
            }
    }
}

/// Full-screen pager over the history, starting at the tapped photo.
private struct HistoryViewer: View {
    let assets: [PHAsset]
    @State private var index: Int
    @State private var sharePayload: SharePayload?
    @State private var isPreparingShare = false
    @Environment(\.dismiss) private var dismiss

    init(assets: [PHAsset], start: Int) {
        self.assets = assets
        _index = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(assets.enumerated()), id: \.element.localIdentifier) { i, asset in
                    HistoryPage(asset: asset, isCurrent: i == index, isNear: abs(i - index) <= 1).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            HStack {
                circleButton("xmark", id: "history.close") { dismiss() }
                Spacer()
                if let date = assets[safe: index]?.creationDate {
                    Text(date, format: .dateTime.day().month(.abbreviated).year())
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("history.date")
                }
                Spacer()
                if isPreparingShare {
                    ProgressView().tint(.white).frame(width: 40, height: 40)
                } else {
                    circleButton("square.and.arrow.up", id: "history.share") { share() }
                }
            }
            .padding(.horizontal)
        }
        .sheet(item: $sharePayload) { ShareSheet(items: $0.items) }
        .statusBarHidden()
    }

    private func circleButton(_ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.14), in: Circle())
        }
        .accessibilityIdentifier(id)
    }

    private func share() {
        guard let asset = assets[safe: index], !isPreparingShare else { return }
        isPreparingShare = true
        Task {
            async let caption = ShareCaptionBuilder.caption(for: asset)
            if let file = await ShareLoader.fileURL(for: asset) {
                sharePayload = SharePayload(file: file, caption: await caption)
            }
            isPreparingShare = false
        }
    }
}

private struct HistoryPage: View {
    let asset: PHAsset
    let isCurrent: Bool
    /// Current page or a neighbour: only these hold a full-size image, so a 500-photo history stays light.
    let isNear: Bool
    @State private var image: UIImage?
    @State private var playback: VideoPlayback?
    @AppStorage("videoMuted") private var muted = true

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
            if let playback {
                PlayerLayerView(player: playback.player)
                VStack {
                    Spacer()
                    VideoControls(playback: playback, muted: $muted)
                        .padding()
                        .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: isNear) {
            guard isNear else { image = nil; return }
            for await img in ImagePipeline.shared.images(for: asset) { image = img }
        }
        .task(id: isCurrent) {
            guard asset.mediaType == .video else { return }
            if isCurrent {
                let p = VideoPlayback()
                playback = p
                await p.load(asset, muted: muted)
            } else {
                playback?.pause()
                playback = nil
            }
        }
        .onChange(of: muted) { _, m in playback?.player.isMuted = m }
        .onDisappear { playback?.pause() }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
