import SwiftUI
import MemoriKit

extension Tip {
    var message: String {
        switch self {
        case .swipeDownAlbum: "Swipe down to put a photo in an album."
        case .share: "Swipe up to send it to someone in it"
        case .trashSafe: "Not deleted yet: you review your let-go photos before anything is removed."
        case .homeCategories: "Try another way in: On This Day, Recents, Random, or any month."
        case .focus: "Tap the photo for Focus."
        }
    }

    var symbol: String {
        switch self {
        case .swipeDownAlbum: "arrow.down"
        case .share: "square.and.arrow.up"
        case .trashSafe: "trash"
        case .homeCategories: "square.grid.2x2"
        case .focus: "arrow.up.left.and.arrow.down.right"
        }
    }

    /// Card tips sit at the bottom edge of the card (usually letterbox, not the photo's middle) pointing down, like the
    /// swipe they teach; the others point at the top edge of their control.
    fileprivate var pointsIntoCard: Bool { self == .swipeDownAlbum || self == .focus }
}

/// Where each tip's control is on screen, collected with `coachAnchor(_:)`.
nonisolated struct CoachAnchorKey: PreferenceKey {
    static var defaultValue: [Tip: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [Tip: Anchor<CGRect>], nextValue: () -> [Tip: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks this view as the thing these tips point at. One call per view: a second one would replace the first.
    func coachAnchor(_ tips: Tip...) -> some View {
        anchorPreference(key: CoachAnchorKey.self, value: .bounds) { a in
            Dictionary(uniqueKeysWithValues: tips.map { ($0, a) })
        }
    }

    /// Shows `tip` (if any) as a bubble above its anchor inside this view. Only the bubble takes touches,
    /// so swiping carries on around it; it goes away when tapped, on the next swipe, or after 3.5 s.
    func coachMarks(_ tip: Tip?, onDismiss: @escaping (Tip) -> Void) -> some View {
        overlayPreferenceValue(CoachAnchorKey.self) { anchors in
            GeometryReader { proxy in
                if let tip, let anchor = anchors[tip] {
                    let r = proxy[anchor]
                    let target = CGPoint(x: r.midX, y: tip.pointsIntoCard ? r.maxY - 6 : r.minY - 4)
                    let width = min(280, proxy.size.width - 32)
                    let x0 = min(max(target.x - width / 2, 16), proxy.size.width - width - 16)
                    CoachMark(tip: tip, width: width, arrowX: target.x - x0) { onDismiss(tip) }
                        .alignmentGuide(.leading) { _ in -x0 }
                        .alignmentGuide(.top) { d in d.height - target.y }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                        .id(tip)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: tip)
        }
    }
}

/// A paper note with a small arrow underneath.
struct CoachMark: View {
    let tip: Tip
    let width: CGFloat
    /// Where the arrow sits, from the bubble's leading edge.
    let arrowX: CGFloat
    let onDismiss: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: tip.symbol).foregroundStyle(theme.accent)
                Text(tip.message)
                    .font(theme.headline(.subheadline))
                    .foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(width: width)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.cardCorner + 4))
            .overlay(RoundedRectangle(cornerRadius: theme.cardCorner + 4).strokeBorder(theme.amber.opacity(0.45)))
            ArrowDown()
                .fill(theme.surface)
                .frame(width: 18, height: 9)
                .offset(x: min(max(arrowX, 18), width - 18) - width / 2, y: -0.5)
        }
        .frame(width: width)
        .compositingGroup()
        .shadow(color: Color(hex: 0x3B2A20).opacity(0.22), radius: 10, y: 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Dismisses the tip")
        .accessibilityIdentifier("coach.\(tip.rawValue)")
        .task(id: tip) {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { onDismiss() }
        }
    }
}

private struct ArrowDown: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
