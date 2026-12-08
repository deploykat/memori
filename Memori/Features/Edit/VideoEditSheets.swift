import AVFoundation
import Photos
import SwiftUI
import MemoriKit

enum VideoEdit: String, Identifiable {
    case compress, trim, split
    var id: String { rawValue }

    var title: String {
        switch self { case .compress: "Compress"; case .trim: "Trim"; case .split: "Split" }
    }
    var pastTense: String {
        switch self { case .compress: "Compressed"; case .trim: "Trimmed"; case .split: "Split" }
    }
    var progressive: String {
        switch self { case .compress: "Compressing"; case .trim: "Trimming"; case .split: "Splitting" }
    }
}

/// Re-encode a video smaller; the original then goes through the normal delete review.
struct CompressSheet: View {
    @Environment(\.theme) private var theme
    let asset: PHAsset
    /// Called once the job is queued; the export continues in the background (EditJobs).
    let onStarted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(EditJobs.self) private var edits
    @State private var quality: VideoEditor.Quality = .p1080
    @State private var bytes: Int64?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        LabeledContent("Current size", value: bytes.map(Bytes.format) ?? "…")
                        LabeledContent("Resolution", value: "\(asset.pixelWidth)×\(asset.pixelHeight)")
                        Picker("Quality", selection: $quality) {
                            ForEach(VideoEditor.Quality.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    // A smaller copy is saved to Photos (same date and location) in the background; the original
                    // moves to Review so deleting it is confirmed there.
                    Section {
                        Button("Compress", action: run)
                            .accessibilityIdentifier("compress.run")
                    }
                }
                .listRowBackground(theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background { ThemeBackground() }
            .navigationTitle("Compress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .task { bytes = await AssetSize.bytes(for: [asset.localIdentifier])[asset.localIdentifier] }
    }

    private func run() {
        let id = asset.localIdentifier
        let quality = quality
        edits.start(.compress, asset: asset) { progress in
            try await VideoEditor.compress(id, quality: quality, progress: progress)
        }
        onStarted()
        dismiss()
    }
}

/// Keep only part of a video (no re-encode); the original then goes through the delete review.
struct TrimSheet: View {
    @Environment(\.theme) private var theme
    let asset: PHAsset
    /// Called once the job is queued; the export continues in the background (EditJobs).
    let onStarted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(EditJobs.self) private var edits
    @State private var playback = VideoPlayback()
    @State private var start: Double = 0
    @State private var end: Double = 0
    @State private var boundary: Any?
    @State private var frames: [UIImage] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                PlayerLayerView(player: playback.player)
                    .background(.black)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCorner))
                    .frame(maxHeight: .infinity)

                RangeSlider(start: $start, end: $end, duration: max(asset.duration, 0.1), frames: frames) { t in
                    playback.pause()
                    playback.seek(to: t)
                }
                .frame(height: 56)

                HStack {
                    Text(VideoControls.format(start))
                    Spacer()
                    Button { playRange() } label: { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.title2) }
                        .accessibilityIdentifier("trim.play")
                    Spacer()
                    Text(VideoControls.format(end))
                }
                .font(.subheadline.monospacedDigit())

                Text("New length \(VideoControls.format(end - start))")
                    .font(.footnote).foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("trim.length")
            }
            .padding()
            .foregroundStyle(theme.text)
            .background { ThemeBackground() }
            .navigationTitle("Trim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(end - start >= asset.duration - 0.05)
                        .accessibilityIdentifier("trim.save")
                }
            }
        }
        .task {
            end = asset.duration
            await playback.load(asset, muted: true)
            playback.pause()
            if let av = playback.player.currentItem?.asset {
                frames = await Filmstrip.frames(of: av, duration: asset.duration, count: 10)
            }
        }
        .onDisappear { playback.tearDown() }
    }

    private func playRange() {
        if playback.isPlaying { playback.pause(); return }
        if let boundary { playback.player.removeTimeObserver(boundary) }
        playback.seek(to: start)
        boundary = playback.player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(seconds: end, preferredTimescale: 600))], queue: .main) { [playback] in
            MainActor.assumeIsolated { playback.pause() }
        }
        playback.play()
    }

    private func save() {
        playback.pause()
        let id = asset.localIdentifier
        let range = start...end
        edits.start(.trim, asset: asset) { progress in
            try await VideoEditor.trim(id, range: range, progress: progress)
        }
        onStarted()
        dismiss()
    }
}

/// Cut a video in two (no re-encode); both clips are saved and the original goes through the delete review.
struct SplitSheet: View {
    @Environment(\.theme) private var theme
    let asset: PHAsset
    /// Called once the job is queued; the export continues in the background (EditJobs).
    let onStarted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(EditJobs.self) private var edits
    @State private var playback = VideoPlayback()
    @State private var cut: Double = 0

    private var duration: Double { max(asset.duration, 0.1) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                PlayerLayerView(player: playback.player)
                    .background(.black)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCorner))
                    .frame(maxHeight: .infinity)

                Slider(value: $cut, in: 0...duration) { editing in
                    if !editing { cut = SplitPoint.clamp(cut, duration: duration) }
                }
                .tint(theme.accent)
                .onChange(of: cut) { _, t in
                    playback.pause()
                    playback.seek(to: t)
                }
                .accessibilityIdentifier("split.slider")

                HStack {
                    Text(VideoControls.format(SplitPoint.clamp(cut, duration: duration)))
                        .accessibilityIdentifier("split.first")
                    Spacer()
                    Image(systemName: "scissors").foregroundStyle(theme.accent)
                    Spacer()
                    Text(VideoControls.format(duration - SplitPoint.clamp(cut, duration: duration)))
                        .accessibilityIdentifier("split.second")
                }
                .font(.subheadline.monospacedDigit())
            }
            .padding()
            .foregroundStyle(theme.text)
            .background { ThemeBackground() }
            .navigationTitle("Split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!SplitPoint.canSplit(duration: asset.duration))
                        .accessibilityIdentifier("split.save")
                }
            }
        }
        .task {
            cut = SplitPoint.clamp(duration / 2, duration: duration)
            await playback.load(asset, muted: true)
            playback.pause()
            playback.seek(to: cut)
        }
        .onDisappear { playback.tearDown() }
    }

    private func save() {
        playback.pause()
        let id = asset.localIdentifier
        let at = SplitPoint.clamp(cut, duration: duration)
        edits.start(.split, asset: asset) { progress in
            try await VideoEditor.split(id, at: at, progress: progress)
        }
        onStarted()
        dismiss()
    }
}

/// Two-handle time range picker over a filmstrip of the video: outside the range is dimmed, the kept part is framed.
struct RangeSlider: View {
    @Binding var start: Double
    @Binding var end: Double
    let duration: Double
    var frames: [UIImage] = []
    let onScrub: (Double) -> Void
    @Environment(\.theme) private var theme

    /// Touch width of each handle; the strip runs between the handles' centres.
    private let knob: CGFloat = 28
    private let minGap = 0.5

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - knob
            let height = geo.size.height - 8
            let x = { (t: Double) in CGFloat(t / duration) * width }
            ZStack(alignment: .leading) {
                strip(width: width, height: height)
                    .overlay(alignment: .leading) {
                        Color.black.opacity(0.55).frame(width: x(start))
                    }
                    .overlay(alignment: .trailing) {
                        Color.black.opacity(0.55).frame(width: max(0, width - x(end)))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .offset(x: knob / 2)
                Rectangle()
                    .strokeBorder(theme.accent, lineWidth: 3)
                    .frame(width: max(0, x(end) - x(start)), height: height)
                    .offset(x: x(start) + knob / 2)
                handle(id: "trim.start").offset(x: x(start))
                    .gesture(DragGesture(coordinateSpace: .named("track")).onChanged { v in
                        start = min(max(0, Double((v.location.x - knob / 2) / width) * duration), end - minGap)
                        onScrub(start)
                    })
                handle(id: "trim.end").offset(x: x(end))
                    .gesture(DragGesture(coordinateSpace: .named("track")).onChanged { v in
                        end = max(min(duration, Double((v.location.x - knob / 2) / width) * duration), start + minGap)
                        onScrub(end)
                    })
            }
            .frame(maxHeight: .infinity)
            .coordinateSpace(name: "track")
        }
    }

    private func strip(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(frames.indices, id: \.self) { i in
                Image(uiImage: frames[i])
                    .resizable()
                    .scaledToFill()
                    .frame(width: width / CGFloat(frames.count), height: height)
                    .clipped()
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .background(.fill.tertiary)
        .animation(.easeOut(duration: 0.2), value: frames.count)
    }

    private func handle(id: String) -> some View {
        // White like the system slider knob: `theme.surface` disappears against dark/AMOLED backgrounds.
        Capsule()
            .fill(.white)
            .overlay(Capsule().strokeBorder(theme.accent, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.35), radius: 2)
            .frame(width: 14)
            .frame(width: knob)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -8))
            .accessibilityIdentifier(id)
    }
}

enum Filmstrip {
    /// `count` small frames spread evenly over the video, in order. Empty if the video can't be read (e.g. still in iCloud).
    @concurrent
    nonisolated static func frames(of asset: AVAsset, duration: Double, count: Int) async -> [UIImage] {
        guard duration > 0, count > 0 else { return [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        let times = (0..<count).map { CMTime(seconds: duration * (Double($0) + 0.5) / Double(count), preferredTimescale: 600) }
        var images: [UIImage] = []
        for await result in generator.images(for: times) {
            if let image = try? result.image { images.append(UIImage(cgImage: image)) }
        }
        return images
    }
}
