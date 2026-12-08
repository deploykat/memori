// Renders the "Paw" supporter icon: one small flat cat paw in the centre on cream paper. No text, no outline.
//   swift scripts/make-icon-paw.swift <out.png>
// No alpha channel: App Store Connect rejects app icons with transparency.
import AppKit
import CoreGraphics
let S: CGFloat = 1024
func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let paper = rgb(0xF4ECDF), rose = rgb(0xC9705F)
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Top-left coordinates, like a screen.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)
ctx.setFillColor(paper); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
ctx.setFillColor(rose)
let cx = S / 2, cy = S / 2 + 85
// Main pad: one smooth rounded triangle (a triangle filled and stroked with a thick round join).
let pad = CGMutablePath()
pad.addLines(between: [CGPoint(x: cx, y: cy - 45), CGPoint(x: cx + 95, y: cy + 80), CGPoint(x: cx - 95, y: cy + 80)])
pad.closeSubpath()
ctx.addPath(pad); ctx.fillPath()
ctx.setStrokeColor(rose); ctx.setLineWidth(120); ctx.setLineJoin(.round)
ctx.addPath(pad); ctx.strokePath()
// Four toe beans in an arc above the pad, tilted outward.
for (dx, dy, angle) in [(-175.0, -155.0, -0.45), (-65.0, -225.0, -0.12), (65.0, -225.0, 0.12), (175.0, -155.0, 0.45)] {
    ctx.saveGState()
    ctx.translateBy(x: cx + CGFloat(dx), y: cy + CGFloat(dy))
    ctx.rotate(by: CGFloat(angle))
    ctx.fillEllipse(in: CGRect(x: -44, y: -58, width: 88, height: 116))
    ctx.restoreGState()
}
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
