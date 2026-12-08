import SwiftUI

/// A small line-art cat face for the Autumn Sakura theme (Home title): wide mochi head, small pointed ears, dot eyes, ω mouth,
/// a few whiskers. Drawn in a 120 × 90 box and scaled to fit; strokes in the theme's ink.
struct CatFace: View {
    var color: Color?
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 120, size.height / 90)
            ctx.translateBy(x: (size.width - 120 * s) / 2, y: (size.height - 90 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            let ink = GraphicsContext.Shading.color(color ?? theme.text)
            ctx.stroke(Self.head, with: ink, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            ctx.stroke(Self.mouth, with: ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            ctx.stroke(Self.whiskers, with: ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            for x in [44.0, 76.0] {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 4, y: 47, width: 8, height: 9)), with: ink)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 57, y: 57, width: 6, height: 4)), with: ink)
        }
        .aspectRatio(120 / 90, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// A wide, mochi-like head: small pointed ears on top, cheeks bulging out at eye level, a round chin.
    private static let head: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 24, y: 28))
        p.addLine(to: CGPoint(x: 30, y: 7))
        p.addLine(to: CGPoint(x: 46, y: 20))
        p.addQuadCurve(to: CGPoint(x: 74, y: 20), control: CGPoint(x: 60, y: 16))
        p.addLine(to: CGPoint(x: 90, y: 7))
        p.addLine(to: CGPoint(x: 96, y: 28))
        p.addCurve(to: CGPoint(x: 115, y: 58), control1: CGPoint(x: 110, y: 34), control2: CGPoint(x: 116, y: 46))
        p.addCurve(to: CGPoint(x: 60, y: 86), control1: CGPoint(x: 114, y: 77), control2: CGPoint(x: 90, y: 86))
        p.addCurve(to: CGPoint(x: 5, y: 58), control1: CGPoint(x: 30, y: 86), control2: CGPoint(x: 6, y: 77))
        p.addCurve(to: CGPoint(x: 24, y: 28), control1: CGPoint(x: 4, y: 46), control2: CGPoint(x: 10, y: 34))
        p.closeSubpath()
        return p
    }()

    /// ω
    private static let mouth: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 51, y: 64))
        p.addQuadCurve(to: CGPoint(x: 60, y: 64), control: CGPoint(x: 55.5, y: 72))
        p.addQuadCurve(to: CGPoint(x: 69, y: 64), control: CGPoint(x: 64.5, y: 72))
        return p
    }()

    /// Short whiskers drawn on the cheeks.
    private static let whiskers: Path = {
        var p = Path()
        for (a, b) in [((13.0, 57.0), (31.0, 60.0)), ((14.0, 68.0), (31.0, 65.0)),
                       ((107.0, 57.0), (89.0, 60.0)), ((106.0, 68.0), (89.0, 65.0))] {
            p.move(to: CGPoint(x: a.0, y: a.1))
            p.addLine(to: CGPoint(x: b.0, y: b.1))
        }
        return p
    }()
}

#Preview {
    CatFace().frame(width: 120).padding()
}
