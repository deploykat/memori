import SwiftUI
import UIKit

/// The full-screen backdrop of the current theme: its background colour, the Winter Night starry sky, or Deep Space.
/// Use behind whole screens (`.background { ThemeBackground() }`); it ignores the safe area.
struct ThemeBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            switch theme.backdrop {
            case .plain: theme.background
            // Stars only at night: Winter Night's light mode is a plain snowy-morning colour.
            case .stars: if scheme == .dark { StarrySky(black: theme.blackSky) } else { theme.background }
            case .deepSpace: DeepSpaceSky()
            }
        }
        .ignoresSafeArea()
    }
}

/// A navy-to-darker gradient with small static stars, rendered once at screen size and cropped to fit,
/// so resizing sheets, the keyboard or the redrawing swipe deck only composite one cached bitmap.
struct StarrySky: View {
    /// AMOLED: the same stars on pure black.
    var black = false

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                Image(uiImage: black ? StarField.blackScreen : StarField.screen)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            .clipped()
    }
}

enum StarField {
    /// The sky for the largest screen side squared, so it covers portrait and landscape.
    static let screen: UIImage = render(side, black: false)
    /// The AMOLED sky: identical stars, pure black behind them.
    static let blackScreen: UIImage = render(side, black: true)

    private static var side: CGSize {
        let bounds = UIScreen.main.bounds
        let side = max(bounds.width, bounds.height)
        return CGSize(width: side, height: side)
    }

    private static func render(_ size: CGSize, black: Bool) -> UIImage {
        let w = size.width, h = size.height
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { r in
            let cg = r.cgContext
            let colors = black
                ? [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
                : [UIColor(hex: 0x131C3A).cgColor, UIColor(hex: 0x0B1020).cgColor, UIColor(hex: 0x05070F).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                         locations: [0, 0.45, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            }
            // Same seed every time: the sky never rearranges. Density scales with the area.
            var rng = SplitMix64(seed: 0x5EED_57A2)
            let count = max(14, Int(w * h / 2600))
            for _ in 0..<count {
                let x = rng.unit() * w, y = rng.unit() * h
                let big = rng.unit() < 0.08
                let radius = big ? 0.9 + rng.unit() * 0.5 : 0.35 + rng.unit() * 0.7
                // Fewer, dimmer stars low in the sky.
                let alpha = (0.35 + rng.unit() * 0.6) * (1 - 0.45 * y / h)
                let tint = rng.unit() < 0.25 ? UIColor(hex: 0xBFD6FF) : UIColor(hex: 0xF2F5FF)
                if big {
                    cg.setFillColor(tint.withAlphaComponent(alpha * 0.08).cgColor)
                    cg.fillEllipse(in: CGRect(x: x - radius * 2.2, y: y - radius * 2.2, width: radius * 4.4, height: radius * 4.4))
                }
                cg.setFillColor(tint.withAlphaComponent(alpha).cgColor)
                cg.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
    }
}

/// Deep Space: pure black (AMOLED pixels stay off), a faint violet-and-teal nebula high up, and fewer, finer stars
/// than Winter Night. Rendered once and cached, like `StarrySky`.
struct DeepSpaceSky: View {
    var body: some View {
        Color.black
            .overlay(alignment: .top) {
                Image(uiImage: DeepSpaceField.screen).resizable().scaledToFill().accessibilityHidden(true)
            }
            .clipped()
    }
}

enum DeepSpaceField {
    static let screen: UIImage = {
        let bounds = UIScreen.main.bounds
        let side = max(bounds.width, bounds.height)
        return render(CGSize(width: side, height: side))
    }()

    private static func render(_ size: CGSize) -> UIImage {
        let w = size.width, h = size.height
        return UIGraphicsImageRenderer(size: size).image { r in
            let cg = r.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            let space = CGColorSpaceCreateDeviceRGB()
            // Nebula: two soft radial glows, very low alpha so the rest of the screen stays true black.
            for (cx, cy, radius, hex, alpha) in [(0.78, 0.16, 0.42, UInt32(0x6B3FD1), 0.22),
                                                 (0.62, 0.24, 0.30, UInt32(0x1E8C9E), 0.12),
                                                 (0.15, 0.62, 0.28, UInt32(0x5A2E9E), 0.08)] {
                let c = UIColor(hex: hex)
                let colors = [c.withAlphaComponent(alpha).cgColor, c.withAlphaComponent(0).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                    let center = CGPoint(x: cx * w, y: cy * h)
                    cg.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center,
                                          endRadius: radius * w, options: [])
                }
            }
            var rng = SplitMix64(seed: 0xD33F_5BACE)
            let count = max(10, Int(w * h / 4200))
            for _ in 0..<count {
                let x = rng.unit() * w, y = rng.unit() * h
                let bright = rng.unit() < 0.05
                let radius = bright ? 1.0 + rng.unit() * 0.4 : 0.3 + rng.unit() * 0.55
                let alpha = 0.3 + rng.unit() * 0.6
                let tint = rng.unit() < 0.3 ? UIColor(hex: 0xD9C8FF) : UIColor(hex: 0xF4F2FF)
                if bright {
                    cg.setFillColor(tint.withAlphaComponent(alpha * 0.1).cgColor)
                    cg.fillEllipse(in: CGRect(x: x - radius * 2.5, y: y - radius * 2.5, width: radius * 5, height: radius * 5))
                }
                cg.setFillColor(tint.withAlphaComponent(alpha).cgColor)
                cg.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
    }
}

/// A tiny seeded RNG (the standard library has none), so star positions are stable between launches.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in 0..<1.
    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
}

extension Theme {
    /// Fill for bars that sit over a full-screen backdrop: the plain colour, or see-through over the starry sky.
    var barBackground: Color { backdrop == .plain ? background : .clear }
}
