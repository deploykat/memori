// Renders the Memori app icon: a low-detail autumn-sakura branch with flat rose blossoms in front of a soft
// pale-rose sun, on cream paper, with a gentle shadow under the branch.
//   swift scripts/make-icon-sakura.swift Memori/Assets.xcassets/AppIcon.appiconset/AppIcon.png
// No alpha channel: App Store Connect rejects app icons with transparency.
import AppKit
import CoreGraphics
let S: CGFloat = 1024
let cs = CGColorSpaceCreateDeviceRGB()
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let paper = rgb(0xF4ECDF), rose = rgb(0xC9705F), ink = rgb(0x3B2A20), sun = rgb(0xE3A193)
func petal(_ len: CGFloat) -> CGPath {
    let w = len * 0.77, p = CGMutablePath(); let tip = -len, notch = len * 0.17, half = w / 2
    p.move(to: .zero)
    p.addCurve(to: CGPoint(x: -half * 0.55, y: tip + len * 0.013), control1: CGPoint(x: -half * 1.25, y: -len * 0.35), control2: CGPoint(x: -half * 1.1, y: tip + len * 0.033))
    p.addLine(to: CGPoint(x: 0, y: tip + notch))
    p.addLine(to: CGPoint(x: half * 0.55, y: tip + len * 0.013))
    p.addCurve(to: .zero, control1: CGPoint(x: half * 1.1, y: tip + len * 0.033), control2: CGPoint(x: half * 1.25, y: -len * 0.35))
    p.closeSubpath(); return p
}
func blossom(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, _ rot: CGFloat) {
    let path = CGMutablePath()
    for i in 0..<5 {
        let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rot + CGFloat(i) * 72 * .pi / 180)
        path.addPath(petal(r), transform: t)
    }
    ctx.setFillColor(rose); ctx.addPath(path); ctx.fillPath(using: .winding)
    ctx.setFillColor(paper); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.14, y: c.y - r * 0.14, width: r * 0.28, height: r * 0.28))
}
func stroke(_ ctx: CGContext, _ pts: [CGPoint], _ w0: CGFloat, _ w1: CGFloat) {
    // tapered branch: draw segments with decreasing width
    let n = 24
    func bez(_ t: CGFloat) -> CGPoint {
        let a = pts[0], b = pts[1], c = pts[2], d = pts[3], u = 1 - t
        return CGPoint(x: u*u*u*a.x + 3*u*u*t*b.x + 3*u*t*t*c.x + t*t*t*d.x, y: u*u*u*a.y + 3*u*u*t*b.y + 3*u*t*t*c.y + t*t*t*d.y)
    }
    ctx.setStrokeColor(ink); ctx.setLineCap(.round)
    for i in 0..<n {
        let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n)
        ctx.setLineWidth(w0 + (w1 - w0) * t0)
        ctx.move(to: bez(t0)); ctx.addLine(to: bez(t1)); ctx.strokePath()
    }
}
do {
    let withSun = true
    let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(paper); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
    if withSun { ctx.setFillColor(sun); ctx.fillEllipse(in: CGRect(x: 380, y: 170, width: 470, height: 470)) }
    // soft shadow for the whole branch layer
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0x3B2A20, 0.22))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    // main branch from lower-left, sweeping up to the right
    stroke(ctx, [CGPoint(x: -40, y: 860), CGPoint(x: 260, y: 760), CGPoint(x: 520, y: 640), CGPoint(x: 880, y: 330)], 70, 16)
    // two twigs
    stroke(ctx, [CGPoint(x: 400, y: 690), CGPoint(x: 430, y: 560), CGPoint(x: 400, y: 470), CGPoint(x: 330, y: 380)], 26, 10)
    stroke(ctx, [CGPoint(x: 600, y: 590), CGPoint(x: 680, y: 620), CGPoint(x: 760, y: 680), CGPoint(x: 830, y: 760)], 24, 10)
    blossom(ctx, CGPoint(x: 880, y: 320), 92, 0.2)
    blossom(ctx, CGPoint(x: 700, y: 440), 110, -0.3)
    blossom(ctx, CGPoint(x: 330, y: 370), 96, 0.5)
    blossom(ctx, CGPoint(x: 520, y: 600), 78, 0.1)
    blossom(ctx, CGPoint(x: 840, y: 770), 88, -0.2)
    blossom(ctx, CGPoint(x: 230, y: 760), 70, 0.4)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
    // two falling petals
    for (p, r, a) in [(CGPoint(x: 560, y: 860), CGFloat(42), CGFloat(0.6)), (CGPoint(x: 180, y: 520), CGFloat(32), CGFloat(-0.8))] {
        let t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a).translatedBy(x: 0, y: r / 2)
        ctx.setFillColor(rose); ctx.addPath(petal(r).copy(using: [t])!); ctx.fillPath()
    }
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
