import AVFoundation
import Photos
import SwiftUI

/// Autoplaying, looping video with a minimal scrubber. Sound follows the global mute toggle (in `VideoControls`).
@Observable
final class VideoPlayback {
    let player = AVPlayer()
    private(set) var current: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    var isScrubbing = false
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    func load(_ asset: PHAsset, muted: Bool) async {
        guard let item = await ImagePipeline.shared.playerItem(for: asset) else { return }
        AppAudio.configure()
        player.replaceCurrentItem(with: item)
        player.isMuted = muted
        duration = asset.duration
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.current = t.seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.player.seek(to: .zero)
                self?.player.play()
            }
        }
        play()
    }

    func play() { player.play(); isPlaying = true }
    func pause() { player.pause(); isPlaying = false }
    func toggle() { isPlaying ? pause() : play() }

    func seek(to seconds: Double) {
        current = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func tearDown() {
        pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class View: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> View {
        let v = View()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ v: View, context: Context) {
        v.playerLayer.player = player
    }
}

struct VideoControls: View {
    @Bindable var playback: VideoPlayback
    @Binding var muted: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Button { playback.toggle() } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("video.playPause")
                Spacer()
                Button { muted.toggle() } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.title3).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityIdentifier("rail.mute")
                .accessibilityLabel(muted ? "Unmute" : "Mute")
            }
            Slider(
                value: Binding(get: { playback.current }, set: { playback.seek(to: $0) }),
                in: 0...max(playback.duration, 0.1),
                onEditingChanged: { playback.isScrubbing = $0 }
            )
            .tint(.white)
            HStack {
                Text(Self.format(playback.current))
                Spacer()
                Text("-" + Self.format(max(0, playback.duration - playback.current)))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .shadow(color: .black.opacity(0.5), radius: 3)
    }

    static func format(_ s: Double) -> String {
        Duration.seconds(s.isFinite ? s : 0).formatted(.time(pattern: .minuteSecond))
    }
}
