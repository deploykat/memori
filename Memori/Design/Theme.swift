import SwiftUI
import UIKit

/// Every colour, font and feel knob the UI reads, so a theme swaps the whole look at once.
/// Read it with `@Environment(\.theme)`; the app injects the chosen one (`Theme.named`) at the root.
struct Theme: Sendable {
    /// What fills the screen behind the content.
    enum Backdrop: Sendable { case plain, stars, deepSpace }
    /// The milestone celebration that drifts down the screen.
    enum Milestone: Sendable { case petals, stars }

    /// Saved in `SettingKey.theme`; never rename one.
    let id: String
    let name: String
    /// `surface` doubles as the photo-print paper.
    var background, surface: Color
    let text, secondary, accent, amber: Color
    let keepTint, deleteTint, albumTint: Color
    /// Font design for headlines: serif, rounded or default.
    let headlineDesign: Font.Design
    /// Weight every headline gets (nil keeps the text style's own weight; call sites can still add `.bold()`).
    let headlineWeight: Font.Weight?
    let cardCorner: CGFloat
    /// Width of the photo-print border around each card.
    let printBorder: CGFloat
    let stampLabels: (delete: String, keep: String, album: String, share: String)
    /// How a card animates when a decision moves the deck along.
    let cardEntry: Animation
    let backdrop: Backdrop
    /// Always dark, whatever Settings → Appearance says.
    let forcesDark: Bool
    let milestone: Milestone
    /// Hook for selling themes later; every theme is free for now.
    let isPremium: Bool
    /// The little line-art cat on Home.
    let showsCat: Bool
    /// Pure-black backgrounds for AMOLED, as (background, surface) dark hex; nil = the theme ignores AMOLED.
    private let amoled: (background: UInt32, surface: UInt32, lightBackground: UInt32, lightSurface: UInt32)?
    /// Set by `black()`: the starry backdrop draws its stars on pure black instead of the navy gradient.
    private(set) var blackSky = false

    /// Headline font for a text style in the theme's design.
    func headline(_ style: Font.TextStyle) -> Font {
        let font = Font.system(style, design: headlineDesign)
        return headlineWeight.map { font.weight($0) } ?? font
    }

    /// False for a theme that is already pure black (Deep Space): Settings hides the Appearance section.
    var hasAppearanceChoice: Bool { !(forcesDark && amoled == nil) }

    /// The same theme with a pure-black dark background (Settings → Appearance → AMOLED). Keeps the id.
    func black() -> Theme {
        guard let amoled else { return self }
        var t = self
        t.background = .dynamic(light: amoled.lightBackground, dark: amoled.background)
        t.surface = .dynamic(light: amoled.lightSurface, dark: amoled.surface)
        t.blackSky = backdrop == .stars
        return t
    }

    /// Display order in Settings.
    /// v1 ships two themes; Deep Space is kept for later (a saved "deepSpace" falls back to Autumn Cat meanwhile).
    static let all: [Theme] = [.autumn, .winterNight]
    /// "autumnCat" (an earlier separate cat theme, dropped 2026-11-06) and any other unknown id fall back to "autumn".
    static let defaultID = "autumn"

    /// The theme saved under `id`; an unknown id falls back to the default.
    static func named(_ id: String) -> Theme {
        all.first { $0.id == id } ?? .autumn
    }

    /// Warm nostalgia: paper cream, ink brown, autumn-sakura rose; dusk charcoal in dark mode. Shows the line-art cat on Home.
    /// Shown as "Autumn Cat"; the id stays "autumn" so saved settings keep working.
    static let autumn = Theme(
        id: "autumn", name: "Autumn Cat",
        background: .dynamic(light: 0xF4ECDF, dark: 0x1F1A17),
        surface: .dynamic(light: 0xFBF7F0, dark: 0x2A2420),
        text: .dynamic(light: 0x3B2A20, dark: 0xF4ECDF),
        secondary: .dynamic(light: 0x8C7A6B, dark: 0xB3A396),
        accent: .dynamic(light: 0xC9705F, dark: 0xD9826F),
        amber: .dynamic(light: 0xC0843A, dark: 0xD99A4E),
        keepTint: .dynamic(light: 0x6F7F5C, dark: 0x9FB08A),
        deleteTint: .dynamic(light: 0xA85A4C, dark: 0xD08273),
        albumTint: .dynamic(light: 0xC0843A, dark: 0xD99A4E),
        headlineDesign: .serif, headlineWeight: nil,
        cardCorner: 6,
        printBorder: 10,
        stampLabels: (delete: "LET GO", keep: "KEEP", album: "TO ALBUM", share: "SHARE"),
        cardEntry: .spring(response: 0.3, dampingFraction: 0.85),
        backdrop: .plain, forcesDark: false, milestone: .petals, isPremium: false, showsCat: true,
        amoled: (background: 0x000000, surface: 0x16120F, lightBackground: 0xF4ECDF, lightSurface: 0xFBF7F0)
    )

    /// Cool winter: dark is a starry navy sky with icy blue (AMOLED puts the stars on pure black); light is a pale
    /// snowy-morning blue-white with navy ink. Bold system type.
    static let winterNight = Theme(
        id: "winterNight", name: "Winter Night",
        background: .dynamic(light: 0xEAF0F7, dark: 0x0B1020),
        surface: .dynamic(light: 0xFAFCFF, dark: 0x151C30),
        text: .dynamic(light: 0x16213A, dark: 0xE6ECF5),
        secondary: .dynamic(light: 0x5C6B84, dark: 0x8A97AD),
        accent: .dynamic(light: 0x2F6FD6, dark: 0x7FB2FF),
        amber: .dynamic(light: 0x9C7F3A, dark: 0xC9B27A),
        keepTint: .dynamic(light: 0x1F9B7A, dark: 0x5FD3B0),
        deleteTint: .dynamic(light: 0xD8445A, dark: 0xFF6B7A),
        albumTint: .dynamic(light: 0x2F6FD6, dark: 0x7FB2FF),
        headlineDesign: .default, headlineWeight: .bold,
        cardCorner: 10,
        printBorder: 8,
        stampLabels: (delete: "DROP", keep: "KEEP", album: "TO ALBUM", share: "SHARE"),
        cardEntry: .spring(response: 0.28, dampingFraction: 0.88),
        backdrop: .stars, forcesDark: false, milestone: .stars, isPremium: false, showsCat: false,
        amoled: (background: 0x000000, surface: 0x0E1322, lightBackground: 0xEAF0F7, lightSurface: 0xFAFCFF)
    )

    /// AMOLED by design: true black everywhere, sparse stars and one faint violet nebula, near-black cards.
    /// Always dark and has no Appearance choice.
    static let deepSpace = Theme(
        id: "deepSpace", name: "Deep Space",
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x0D0C14),
        text: Color(hex: 0xECE9F7),
        secondary: Color(hex: 0x8C88A6),
        accent: Color(hex: 0xB28CFF),
        amber: Color(hex: 0xE8C27E),
        keepTint: Color(hex: 0x6EE7B7),
        deleteTint: Color(hex: 0xFF7A8C),
        albumTint: Color(hex: 0x8FB8FF),
        headlineDesign: .rounded, headlineWeight: .semibold,
        cardCorner: 14,
        printBorder: 6,
        stampLabels: (delete: "DRIFT", keep: "KEEP", album: "TO ALBUM", share: "SHARE"),
        cardEntry: .spring(response: 0.32, dampingFraction: 0.9),
        backdrop: .deepSpace, forcesDark: true, milestone: .stars, isPremium: false, showsCat: false,
        amoled: nil
    )
}

extension EnvironmentValues {
    @Entry var theme: Theme = .autumn
}

extension Color {
    /// `Color(hex: 0x3B2A20)`, sRGB, opaque.
    nonisolated init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// A colour that follows the light / dark appearance.
    /// The provider is nonisolated: SwiftUI resolves colours off the main thread too.
    nonisolated static func dynamic(light: UInt32, dark: UInt32) -> Color {
        let l = UIColor(hex: light), d = UIColor(hex: dark)
        return Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? d : l })
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension UIFont {
    /// The system font in a headline design (serif = New York, rounded = SF Rounded) at a text style's size.
    static func headline(_ style: UIFont.TextStyle, design: Font.Design, weight: UIFont.Weight = .bold) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let desc = UIFont.systemFont(ofSize: base.pointSize, weight: weight).fontDescriptor
        let system: UIFontDescriptor.SystemDesign = switch design {
        case .serif: .serif
        case .rounded: .rounded
        case .monospaced: .monospaced
        default: .default
        }
        return UIFont(descriptor: desc.withDesign(system) ?? desc, size: base.pointSize)
    }
}
