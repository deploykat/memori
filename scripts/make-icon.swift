// Renders the Memori app icon: an original black line-art cat peeking up from the bottom, with "めもり" in
// rounded hiragana above it, on white. (The autumn-sakura icon lives in make-icon-sakura.swift.)
//   swift scripts/make-icon.swift <variant> <out.png>
// Variants: default, black, orange, calico, winter (paw = make-icon-paw.swift). `sh scripts/make-icons.sh` renders all.
// No alpha channel: App Store Connect rejects app icons with transparency.
import AppKit
import CoreGraphics
import CoreText

let S: CGFloat = 1024
func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let variant = CommandLine.arguments.count > 2 ? CommandLine.arguments[1] : "default"
let outPath = CommandLine.arguments.last!
let darkInk = CGColor(red: 0.10, green: 0.09, blue: 0.09, alpha: 1)
let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
// ink = lines and text, face = details drawn on the fill (eyes, nose, mouth, whiskers), fill = cat body, bg = page.
var ink = darkInk, face = darkInk, fill = white, bg = white, text = darkInk
switch variant {
case "default": break
case "black": fill = darkInk; face = white
case "orange": fill = rgb(0xE8A15A); bg = rgb(0xFBF1E1)
case "calico": break
case "winter": bg = rgb(0x0B1020); ink = rgb(0xE6ECF5); face = ink; fill = bg; text = ink
default: fatalError("unknown variant \(variant)")
}
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(bg); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
if variant == "winter" {
    // A few small stars, kept clear of the title and the cat.
    ctx.setFillColor(ink)
    // (top-left coordinates, flipped here because the context is still bottom-left)
    for (x, y0, r) in [(110.0, 120.0, 11.0), (250.0, 60.0, 8.0), (900.0, 110.0, 12.0), (770.0, 55.0, 8.0), (950.0, 290.0, 9.0),
                       (70.0, 330.0, 8.0), (180.0, 420.0, 6.0), (880.0, 440.0, 6.0), (500.0, 50.0, 6.0), (130.0, 240.0, 6.0)] {
        let y = S - y0
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
}

// Title: drawn in CoreGraphics' native bottom-left coordinates.
let font = CTFontCreateWithName("HiraMaruProN-W4" as CFString, 210, nil)
let title = NSAttributedString(string: "めもり", attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): text,
])
let line = CTLineCreateWithAttributedString(title)
let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
ctx.textPosition = CGPoint(x: (S - bounds.width) / 2 - bounds.minX, y: S - 340)
// Stroke the glyphs too: the only rounded hiragana weight on macOS is thin for an icon.
ctx.setTextDrawingMode(.fillStroke); ctx.setStrokeColor(text); ctx.setLineWidth(9); ctx.setLineJoin(.round)
CTLineDraw(line, ctx)

// Everything below uses top-left coordinates.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)
ctx.setLineCap(.round); ctx.setLineJoin(.round)

// Head with two ears, open at the bottom (it continues past the edge).
let head = CGMutablePath()
head.move(to: CGPoint(x: 250, y: 1120))
head.addCurve(to: CGPoint(x: 70, y: 790), control1: CGPoint(x: 120, y: 1060), control2: CGPoint(x: 60, y: 900))   // chubby left cheek
head.addCurve(to: CGPoint(x: 215, y: 590), control1: CGPoint(x: 80, y: 694), control2: CGPoint(x: 140, y: 630))
head.addQuadCurve(to: CGPoint(x: 248, y: 456), control: CGPoint(x: 220, y: 510))           // left ear, outer edge
head.addQuadCurve(to: CGPoint(x: 400, y: 532), control: CGPoint(x: 300, y: 462))           // left ear, inner edge
head.addQuadCurve(to: CGPoint(x: 624, y: 532), control: CGPoint(x: 512, y: 502))           // crown
head.addQuadCurve(to: CGPoint(x: 776, y: 456), control: CGPoint(x: 724, y: 462))           // right ear, inner edge
head.addQuadCurve(to: CGPoint(x: 809, y: 590), control: CGPoint(x: 804, y: 510))           // right ear, outer edge
head.addCurve(to: CGPoint(x: 954, y: 790), control1: CGPoint(x: 884, y: 630), control2: CGPoint(x: 944, y: 694))
head.addCurve(to: CGPoint(x: 774, y: 1120), control1: CGPoint(x: 964, y: 900), control2: CGPoint(x: 904, y: 1060)) // right cheek
ctx.setFillColor(fill); ctx.addPath(head); ctx.fillPath()
if variant == "calico" {
    // Orange and black patches, clipped inside the head.
    ctx.saveGState(); ctx.addPath(head); ctx.clip()
    ctx.setFillColor(rgb(0xE8A15A))
    ctx.fillEllipse(in: CGRect(x: -40, y: 560, width: 400, height: 420))
    ctx.setFillColor(darkInk)
    ctx.fillEllipse(in: CGRect(x: 640, y: 380, width: 380, height: 270))
    ctx.setFillColor(rgb(0xE8A15A))
    ctx.fillEllipse(in: CGRect(x: 700, y: 900, width: 300, height: 260))
    ctx.restoreGState()
}
ctx.setStrokeColor(ink); ctx.setLineWidth(42); ctx.addPath(head); ctx.strokePath()

// Eyes
ctx.setFillColor(face); ctx.setStrokeColor(face)
for x in [392.0, 632.0] { ctx.fillEllipse(in: CGRect(x: x - 30, y: 690, width: 60, height: 70)) }

// Nose: small rounded triangle
let nose = CGMutablePath()
nose.move(to: CGPoint(x: 490, y: 780)); nose.addLine(to: CGPoint(x: 534, y: 780)); nose.addLine(to: CGPoint(x: 512, y: 804))
nose.closeSubpath()
ctx.setLineWidth(14); ctx.addPath(nose); ctx.drawPath(using: .fillStroke)

// ω mouth
let mouth = CGMutablePath()
mouth.move(to: CGPoint(x: 446, y: 812))
mouth.addQuadCurve(to: CGPoint(x: 512, y: 812), control: CGPoint(x: 479, y: 868))
mouth.addQuadCurve(to: CGPoint(x: 578, y: 812), control: CGPoint(x: 545, y: 868))
ctx.move(to: CGPoint(x: 512, y: 804)); ctx.addLine(to: CGPoint(x: 512, y: 812)); ctx.strokePath()
ctx.setLineWidth(22); ctx.addPath(mouth); ctx.strokePath()

// Whiskers
ctx.setLineWidth(16)
for (a, b) in [((236.0, 772.0), (318.0, 784.0)), ((244.0, 836.0), (322.0, 818.0)),
               ((788.0, 772.0), (706.0, 784.0)), ((780.0, 836.0), (702.0, 818.0))] {
    ctx.move(to: CGPoint(x: a.0, y: a.1)); ctx.addLine(to: CGPoint(x: b.0, y: b.1)); ctx.strokePath()
}

try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: outPath))
