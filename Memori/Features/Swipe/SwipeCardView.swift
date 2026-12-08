import Photos
import SwiftUI
import MemoriKit

/// What a swipe asked for. Album files the photo and counts as a keep (`Decision` stays keep/delete).
enum SwipeAction: Equatable {
    case keep, delete, album

    var decision: Decision { self == .delete ? .delete : .keep }
    func tint(_ theme: Theme) -> Color {
        switch self {
        case .keep: theme.keepTint
        case .delete: theme.deleteTint
        case .album: theme.albumTint
        }
    }
}

/// A single photo/video card, full-bleed and aspect-fit like the Photos viewer. Only the top card is
/// interactive and plays video; the actions live in the deck's bottom bar.
struct SwipeCardView: View {
    let card: Card
    let isTop: Bool
    /// Stamp text while dragging left / right; nil uses the theme's wording.
    var labels: (left: String, right: String)? = nil
    /// Dragging down files the photo into an album (off in Trash).
    var allowsAlbum = true
    /// Dragging up opens the share sheet for this photo (off in Trash). Not a decision: the card springs back.
    var allowsShare = true
    /// Called with true when a drag starts and false when it ends, so the deck can show the next card underneath.
    var onDragging: (Bool) -> Void = { _ in }
    /// An upward swipe asked to share this card.
    var onShare: () -> Void = {}
    /// A tap on the photo (Focus mode in the deck); nil = taps do nothing.
    var onTap: (() -> Void)? = nil
    /// Focus mode: no size chip, no video controls, just the photo.
    var chromeHidden = false
    /// True while a pinch zooms the photo, so the deck can draw the card above its bars.
    var onZooming: (Bool) -> Void = { _ in }
    let onDecide: (SwipeAction, CGSize, UIImage?) -> Void

    @Environment(\.theme) private var theme
    @AppStorage("videoMuted") private var muted = true
    @AppStorage(SettingKey.showFileSizes) private var showSizes = true
    @State private var bytes: Int64?
    @State private var zoom: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    /// How far the pinch's centre has moved since it began: the photo follows the fingers.
    @State private var zoomPan: CGSize = .zero
    @State private var cardSize: CGSize = .zero
    @State private var isPinching = false

    @State private var image: UIImage?
    @State private var drag: CGSize = .zero
    @State private var pastThreshold = false
    @State private var isDragging = false
    /// True while the drag gesture is live; flips back on its own when the gesture is cancelled
    /// (a sheet appears mid-drag, the card stops being top), which `onEnded` never hears about.
    @GestureState private var gestureActive = false
    @State private var playback: VideoPlayback?

    static let threshold: CGFloat = 110
    /// Up/down (share/album) needs a longer, clearly vertical pull so a sloppy left/right swipe doesn't trigger it.
    static let verticalThreshold: CGFloat = 220
    /// How much more vertical than sideways a drag must be to count as up/down; anything flatter is left/right.
    static let verticalBias: CGFloat = 1.7

    private var isVideo: Bool { card.asset.mediaType == .video }
    /// Chips and video controls fade as the card is dragged away, gone by the decision threshold.
    private var chromeOpacity: Double { max(0, 1 - Double(dragDistance / (Self.threshold * 0.6))) }

    /// The drag is heading down (toward an album) more than sideways.
    private func isDown(_ t: CGSize) -> Bool { allowsAlbum && t.height > 0 && t.height > abs(t.width) * Self.verticalBias }
    /// The drag is heading up (toward sharing) more than sideways.
    private func isUp(_ t: CGSize) -> Bool { allowsShare && t.height < 0 && -t.height > abs(t.width) * Self.verticalBias }
    /// Distance along the axis that decides this drag.
    private var dragDistance: CGFloat { isDown(drag) ? drag.height : isUp(drag) ? -drag.height : abs(drag.width) }
    /// 0...1 toward the threshold of the axis this drag is on.
    private var dragProgress: CGFloat {
        min(1, dragDistance / (isDown(drag) || isUp(drag) ? Self.verticalThreshold : Self.threshold))
    }

    var body: some View {
        PhotoFrame(asset: card.asset) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
                if let playback {
                    PlayerLayerView(player: playback.player)
                }
            }
        }
        .overlay { stampTint }
        .overlay(alignment: .topLeading) {
            if isTop, showSizes, !chromeHidden, let bytes, bytes > 0, zoom == 1 {
                Text(Bytes.format(bytes))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(10)
                    .opacity(chromeOpacity)
                    .accessibilityIdentifier("card.size")
            }
        }
        .overlay(alignment: .bottom) {
            if isTop, zoom == 1, !chromeHidden, let playback {
                VideoControls(playback: playback, muted: $muted)
                    .opacity(chromeOpacity)
                    .allowsHitTesting(drag == .zero)
            }
        }
        // Fill the space between the header and the bar; drags anywhere in it move the photo.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Zoom the whole card, not inside its frame: like Instagram the photo grows past its edges and over the bars.
        .scaleEffect(zoom, anchor: zoomAnchor)
        .offset(zoomPan)
        .overlay { decisionStamp }
        .offset(drag)
        .rotationEffect(.degrees(Double(drag.width) / 22), anchor: .bottom)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isTop ? "card.top" : "card")
        #if DEBUG
        .accessibilityValue(isTop ? card.id : "") // lets UI tests tell which photo is on top
        #endif
        .gesture(isTop ? dragGesture : nil)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
        .gesture(PinchZoom(isEnabled: isTop, onChange: pinchChanged, onEnd: pinchEnded))
        // Not simultaneous: the video play/pause and mute buttons on the card must win the tap (a pause shouldn't
        // also toggle Focus).
        .gesture(isTop && onTap != nil ? TapGesture().onEnded { onTap?() } : nil)
        .task(id: card.id) {
            for await img in ImagePipeline.shared.images(for: card.asset) {
                image = img
                ImagePipeline.shared.remember(img, for: card.id)
            }
        }
        .task(id: card.id) {
            guard showSizes else { return }
            bytes = await AssetSize.bytes(for: [card.id])[card.id]
        }
        .task(id: isTop) {
            guard isTop, isVideo, playback == nil else { return }
            let p = VideoPlayback()
            playback = p
            await p.load(card.asset, muted: muted)
        }
        .onChange(of: muted) { _, m in playback?.player.isMuted = m }
        .onChange(of: gestureActive) { _, active in
            // A cancelled drag never reaches onEnded: bring the card back and let the deck hide the next one.
            if !active, isDragging { springBack(); endDrag() }
        }
        .onChange(of: isTop) { _, top in
            if !top { endDrag(); drag = .zero }
        }
        .onDisappear {
            playback?.tearDown()
        }
    }

    // MARK: - Swipe

    /// Decision colour washed over the photo while dragging.
    private var stampTint: some View {
        let progress = dragProgress
        return Rectangle().fill(stampColor.opacity(0.22 * progress)).allowsHitTesting(false)
    }

    private var stampColor: Color {
        isDown(drag) ? theme.albumTint : isUp(drag) ? theme.accent : drag.width < 0 ? theme.deleteTint : theme.keepTint
    }

    private var decisionStamp: some View {
        let down = isDown(drag), up = isUp(drag)
        let progress = dragProgress
        let isDelete = !down && !up && drag.width < 0
        let tint = stampColor
        let words = labels ?? (theme.stampLabels.delete, theme.stampLabels.keep)
        return Text(down ? theme.stampLabels.album : up ? theme.stampLabels.share : isDelete ? words.left : words.right)
            .font(theme.headline(.largeTitle).weight(.heavy))
            .tracking(2)
            .foregroundStyle(tint)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(theme.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(lineWidth: 3).foregroundStyle(tint))
            .rotationEffect(.degrees(down || up ? 0 : isDelete ? 14 : -14))
            .scaleEffect(0.8 + 0.2 * progress)
            .opacity(progress)
            .allowsHitTesting(false)
    }

    /// Pinch to look closer, moving the fingers pans; springs back on release (swiping is paused while pinching).
    private func pinchChanged(_ p: PinchZoom.Value) {
        if !isPinching {
            isPinching = true
            onZooming(true)
            if cardSize.width > 0, cardSize.height > 0 {
                zoomAnchor = UnitPoint(x: p.startLocation.x / cardSize.width, y: p.startLocation.y / cardSize.height)
            }
            withAnimation(.spring(response: 0.25)) { drag = .zero }
        }
        zoom = min(5, max(1, p.scale))
        zoomPan = p.pan
    }

    private func pinchEnded() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            zoom = 1
            zoomPan = .zero
        } completion: {
            // Stay above the bars until the photo is back inside its frame.
            if !isPinching { onZooming(false) }
        }
        isPinching = false
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($gestureActive) { _, active, _ in active = true }
            .onChanged { v in
                guard !isPinching, zoom == 1 else { return }
                if !isDragging { isDragging = true; onDragging(true) }
                drag = v.translation
                let t = v.translation
                let past = isUp(t) ? -t.height > Self.verticalThreshold
                    : isDown(t) ? t.height > Self.verticalThreshold : abs(t.width) > Self.threshold
                if past != pastThreshold {
                    pastThreshold = past
                    if past { Haptics.threshold() }
                }
            }
            .onEnded { v in
                guard !isPinching, zoom == 1 else {
                    springBack()
                    endDrag()
                    return
                }
                let t = v.translation, p = v.predictedEndTranslation
                let toAlbum = isDown(t) && (t.height > Self.verticalThreshold || (isDown(p) && p.height > Self.verticalThreshold * 2))
                let toShare = isUp(t) && (-t.height > Self.verticalThreshold || (isUp(p) && -p.height > Self.verticalThreshold * 2))
                let flung = abs(p.width) > Self.threshold * 2.5
                if toAlbum {
                    onDecide(.album, t, image)
                } else if toShare {
                    // Sharing isn't a decision: the card comes back and the sheet opens over it.
                    springBack()
                    onShare()
                } else if isUp(t) || isDown(t) {
                    // Short upward / downward drags spring back.
                    springBack()
                } else if abs(t.width) > Self.threshold || flung {
                    onDecide(t.width < 0 ? .delete : .keep, t, image)
                } else {
                    springBack()
                }
                endDrag()
            }
    }

    private func springBack() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { drag = .zero }
    }

    /// Clears the drag state however the drag finished. Safe to call twice.
    private func endDrag() {
        guard isDragging else { return }
        pastThreshold = false
        isDragging = false
        onDragging(false)
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// A card that has already been decided, animating off-screen from where it was released.
struct FlyingCard: Identifiable {
    let id = UUID()
    let image: UIImage?
    let action: SwipeAction
    let start: CGSize
    /// The card's asset, so the flying photo keeps its shape.
    var asset: PHAsset? = nil
}

struct FlyingCardView: View {
    let card: FlyingCard
    @Environment(\.theme) private var theme
    @State private var gone = false

    var body: some View {
        let end: CGSize = switch card.action {
        case .delete: CGSize(width: -800, height: card.start.height + 80)
        case .keep: CGSize(width: 800, height: card.start.height + 80)
        case .album: CGSize(width: card.start.width, height: 1000)
        }
        let offset = gone ? end : card.start
        PhotoFrame(asset: card.asset) {
            if let image = card.image {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .overlay { Rectangle().fill(card.action.tint(theme).opacity(0.22)) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(offset)
        .rotationEffect(.degrees(Double(offset.width) / 22), anchor: .bottom)
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeIn(duration: 0.28)) { gone = true } }
    }
}

/// The photo area of a card: the asset's own shape, fitted into the space it is given (full-bleed, no border).
/// Shared by the live card and the one flying away so the hand-off doesn't jump.
struct PhotoFrame<Content: View>: View {
    let asset: PHAsset?
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    private var aspect: CGFloat {
        guard let asset, asset.pixelWidth > 0, asset.pixelHeight > 0 else { return 3 / 4 }
        return CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
    }

    var body: some View {
        theme.surface
            .aspectRatio(aspect, contentMode: .fit)
            .overlay { content }
            .clipped()
    }
}

/// Height of the paper strip under a print's photo, where the date is written.
private let printStrip: CGFloat = 32

/// A photo laid out like an old print: paper border, slightly rounded corners, and the month it was taken
/// written on the bottom strip. The photo area takes the asset's shape (at most square), dark where it letterboxes.
/// Used by the onboarding screens; the deck shows photos full-bleed.
struct PhotoPrint<Content: View>: View {
    let asset: PHAsset?
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    private var aspect: CGFloat {
        guard let asset, asset.pixelWidth > 0, asset.pixelHeight > 0 else { return 3 / 4 }
        return min(1, CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight))
    }

    var body: some View {
        VStack(spacing: 0) {
            Color(hex: 0x1F1A17)
                .aspectRatio(aspect, contentMode: .fit)
                .overlay { content }
                .clipped()
                .padding([.horizontal, .top], theme.printBorder)
            HStack {
                if let date = asset?.creationDate {
                    Text(date, format: .dateTime.month(.wide).year())
                        .font(theme.headline(.caption))
                        .foregroundStyle(theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, theme.printBorder + 2)
            .frame(height: printStrip)
        }
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.cardCorner))
    }
}

/// Two-finger pinch that reports the scale and how far the fingers' centre moved, which SwiftUI's `MagnifyGesture` can't.
struct PinchZoom: UIGestureRecognizerRepresentable {
    struct Value {
        var scale: CGFloat
        /// Where the pinch began, in the card's own (untransformed) space.
        var startLocation: CGPoint
        var pan: CGSize
    }

    var isEnabled: Bool
    var onChange: (Value) -> Void
    var onEnd: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var startLocation: CGPoint = .zero
        var startCentre: CGPoint = .zero
        // The card's drag and tap keep working alongside the pinch.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let g = UIPinchGestureRecognizer()
        g.delegate = context.coordinator
        return g
    }

    func updateUIGestureRecognizer(_ g: UIPinchGestureRecognizer, context: Context) {
        g.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ g: UIPinchGestureRecognizer, context: Context) {
        let c = context.coordinator
        // Global points: the card's own space moves and scales with the zoom.
        let centre = context.converter.location(in: .global)
        switch g.state {
        case .began:
            c.startCentre = centre
            c.startLocation = context.converter.location(in: .local)
            fallthrough
        case .changed:
            onChange(Value(scale: g.scale, startLocation: c.startLocation,
                           pan: CGSize(width: centre.x - c.startCentre.x, height: centre.y - c.startCentre.y)))
        case .ended, .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }
}
