import SwiftUI

/// The milestone celebration, drifting down once; replays whenever `trigger` changes. The theme picks the shape:
/// rose and amber petals (Autumn Sakura), falling stars and snow (Winter Night).
/// One Canvas in one TimelineView, removed from the tree after `duration`. Reduce Motion: nothing.
struct PetalsView: View {
    let trigger: Int

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var petals: [Petal] = []
    @State private var start: Date?

    private static let duration: TimeInterval = 2.5

    struct Petal {
        var x: Double, drift: Double, fall: Double, sway: Double, phase: Double
        var spin: Double, size: Double, rose: Bool
    }

    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    Canvas { ctx, size in
                        guard t < Self.duration else { return }
                        ctx.opacity = min(1, (Self.duration - t) / 0.8)
                        for p in petals {
                            let x = p.x * size.width + p.drift * t + sin(t * 2.2 + p.phase) * p.sway
                            let y = -20 + p.fall * t
                            var c = ctx
                            c.translateBy(x: x, y: y)
                            switch theme.milestone {
                            case .petals:
                                c.rotate(by: .radians(p.spin * t + p.phase))
                                c.fill(Self.petalPath(p.size), with: .color(p.rose ? theme.accent : theme.amber))
                            case .stars:
                                c.rotate(by: .radians(p.spin * 0.3 * t + p.phase))
                                if p.rose {
                                    c.fill(Self.starPath(p.size), with: .color(theme.amber))
                                } else {
                                    let r = p.size * 0.22
                                    c.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                                           with: .color(.white.opacity(0.9)))
                                }
                            }
                        }
                    }
                }
                .transition(.identity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
        .onChange(of: trigger) { fire() }
    }

    /// A pointed teardrop, about 1 : 0.6.
    private static func petalPath(_ s: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -s / 2))
        p.addQuadCurve(to: CGPoint(x: 0, y: s / 2), control: CGPoint(x: s * 0.7, y: 0))
        p.addQuadCurve(to: CGPoint(x: 0, y: -s / 2), control: CGPoint(x: -s * 0.7, y: 0))
        return p
    }

    /// A five-point star.
    private static func starPath(_ s: Double) -> Path {
        var p = Path()
        for i in 0..<10 {
            let r = i.isMultiple(of: 2) ? s / 2 : s / 5
            let a = Double(i) * .pi / 5 - .pi / 2
            let point = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }

    private func fire() {
        guard !reduceMotion else { return }
        petals = (0..<24).map { i in
            Petal(
                x: .random(in: 0...1), drift: .random(in: -20...20), fall: .random(in: 220...380),
                sway: .random(in: 8...26), phase: .random(in: 0...6.28), spin: .random(in: -3...3),
                size: .random(in: 12...20), rose: i.isMultiple(of: 2)
            )
        }
        let fired = Date.now
        start = fired
        Task {
            try? await Task.sleep(for: .seconds(Self.duration))
            if start == fired { start = nil; petals = [] }
        }
    }
}
