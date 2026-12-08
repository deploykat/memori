import SwiftUI
import MemoriKit

/// What the share cards promote. Set `appStoreURL` once the app is on the App Store: the card then shows
/// a download badge and the link is shared alongside the image.
enum Promo {
    static let appName = "Memori"
    static let tagline = "Go down the memory lane"
    static let appStoreURL: URL? = nil
    /// Meta requires one for direct Instagram Stories sharing; the menu item stays hidden while nil.
    static let facebookAppID: String? = nil
}

/// Sends an image straight into a new Instagram Story (background layer), skipping the share sheet.
enum InstagramStories {
    private static func url(appID: String) -> URL? {
        URL(string: "instagram-stories://share?source_application=\(appID)")
    }

    static var isAvailable: Bool {
        guard let id = Promo.facebookAppID, let url = url(appID: id) else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    static func share(_ image: UIImage) {
        guard let id = Promo.facebookAppID, let url = url(appID: id), let png = image.pngData() else { return }
        UIPasteboard.general.setItems([["com.instagram.sharedSticker.backgroundImage": png]],
                                      options: [.expirationDate: Date().addingTimeInterval(300)])
        UIApplication.shared.open(url)
    }
}

/// Something worth bragging about.
enum ShareCardKind {
    /// Home stats box.
    case stats(freed: Int64, swiped: Int)
    case achievement(title: String, detail: String, symbol: String, date: Date)
    case progress(percent: Int, freed: Int64, items: Int)
}

/// A 9:16 card (Instagram Story size once rendered at 3×: 1080 × 1920) in the current theme and appearance
/// (light/dark as the app shows it): a cream or dusk print with the cat for Autumn, the starry sky for Winter Night.
struct ShareCard: View {
    let kind: ShareCardKind
    /// The app's appearance; ImageRenderer doesn't inherit it, so it's passed in.
    var scheme: ColorScheme = .light
    static let size = CGSize(width: 360, height: 640)

    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            ThemeBackground()
            glow
            VStack(spacing: 0) {
                Spacer()
                hero
                Spacer()
                footer.padding(.bottom, 44)
            }
            .padding(.horizontal, 32)
            // A thin print border inset from the edge.
            RoundedRectangle(cornerRadius: theme.cardCorner)
                .strokeBorder(theme.secondary.opacity(0.35), lineWidth: 1)
                .padding(16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.text)
        .environment(\.colorScheme, theme.forcesDark ? .dark : scheme)
    }

    /// Soft accent light from the top and amber from the bottom so the plain backgrounds aren't flat.
    private var glow: some View {
        ZStack {
            RadialGradient(colors: [theme.accent.opacity(0.28), .clear], center: .top, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [theme.amber.opacity(0.2), .clear], center: .bottom, startRadius: 0, endRadius: 380)
        }
        .allowsHitTesting(false)
    }

    /// The round medallion above the headline.
    private func badge<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: 120, height: 120)
            .background(theme.surface, in: Circle())
            .overlay(Circle().strokeBorder(theme.amber.opacity(0.5), lineWidth: 1))
    }

    /// The cat for themes that have one, otherwise a symbol.
    private func themedBadge(_ symbol: String, tint: Color) -> some View {
        badge {
            if theme.showsCat {
                CatFace().frame(width: 76, height: 57)
            } else {
                Image(systemName: symbol).font(.system(size: 50, weight: .regular)).foregroundStyle(tint)
            }
        }
    }

    private func headline(_ text: String) -> some View {
        Text(text)
            .font(theme.headline(.largeTitle).weight(.bold))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
    }

    private func subline(_ text: String) -> some View {
        Text(text).font(theme.headline(.title3)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var hero: some View {
        switch kind {
        case let .stats(freed, swiped):
            VStack(spacing: 14) {
                themedBadge("leaf.fill", tint: theme.keepTint).padding(.bottom, 8)
                headline("Revisited \(swiped) memories")
                if freed > 0 { subline("freed \(Bytes.format(freed))") }
            }
        case let .achievement(title, detail, symbol, date):
            VStack(spacing: 18) {
                badge { Image(systemName: symbol).font(.system(size: 54, weight: .regular)).foregroundStyle(theme.amber) }
                Text("A NEW MILESTONE").font(.system(size: 12, weight: .semibold)).tracking(3).foregroundStyle(theme.secondary)
                headline(title)
                subline(detail)
                Text(date, format: .dateTime.day().month(.wide).year().locale(.appEnglish))
                    .font(.system(size: 14)).foregroundStyle(theme.secondary)
            }
        case let .progress(percent, freed, items):
            VStack(spacing: 14) {
                themedBadge("photo.stack.fill", tint: theme.accent).padding(.bottom, 8)
                headline("Revisited \(items) memories")
                if freed > 0 { subline("freed \(Bytes.format(freed))") }
                Text("\(percent)% of my camera roll")
                    .font(.system(size: 14)).foregroundStyle(theme.secondary).padding(.top, 6)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 14) {
            Text("\(Promo.appName) · \(Promo.tagline)").font(theme.headline(.subheadline)).foregroundStyle(theme.secondary)
            if Promo.appStoreURL != nil {
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo").font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Download on the").font(.system(size: 9, weight: .medium))
                        Text("App Store").font(.system(size: 18, weight: .semibold))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.text.opacity(0.5), lineWidth: 1))
            }
        }
    }
}

private struct SharedImage: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Press and hold → a preview of the story card with a Share button.
private struct ShareCardMenu: ViewModifier {
    let kind: () -> ShareCardKind?
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var shared: SharedImage?

    func body(content: Content) -> some View {
        if let current = kind() {
            content
                .contextMenu {
                    Button("Share", systemImage: "square.and.arrow.up") { share(current) }
                        .accessibilityIdentifier("share.card")
                    if InstagramStories.isAvailable {
                        Button("Instagram Stories", systemImage: "camera.circle") {
                            if let image = render(current) { InstagramStories.share(image) }
                        }
                        .accessibilityIdentifier("share.instagram")
                    }
                } preview: {
                    ShareCard(kind: current, scheme: scheme).environment(\.theme, theme).scaleEffect(0.75).frame(width: 270, height: 480)
                }
                .sheet(item: $shared) { ShareSheet(items: $0.items).presentationDetents([.medium, .large]) }
        } else {
            content
        }
    }

    private func render(_ kind: ShareCardKind) -> UIImage? {
        let renderer = ImageRenderer(content: ShareCard(kind: kind, scheme: scheme).environment(\.theme, theme))
        renderer.scale = 3 // 1080 × 1920
        return renderer.uiImage
    }

    private func share(_ kind: ShareCardKind) {
        guard let image = render(kind) else { return }
        #if DEBUG
        try? image.pngData()?.write(to: FileManager.default.temporaryDirectory.appending(path: "share-card.png"))
        #endif
        var items: [Any] = [image]
        if let url = Promo.appStoreURL { items.append(url) }
        shared = SharedImage(items: items)
    }
}

extension View {
    /// Long-press to share `kind` as an image; nil = nothing to share (plain view).
    func shareCard(_ kind: @escaping () -> ShareCardKind?) -> some View {
        modifier(ShareCardMenu(kind: kind))
    }
}

#Preview {
    ScrollView(.horizontal) {
        HStack {
            ShareCard(kind: .stats(freed: 3_400_000_000, swiped: 4210))
            ShareCard(kind: .stats(freed: 3_400_000_000, swiped: 4210), scheme: .dark)
            ShareCard(kind: .achievement(title: "Gigabyte Club", detail: "Free 1 GB", symbol: "externaldrive.fill", date: .now))
            ShareCard(kind: .progress(percent: 64, freed: 12_000_000_000, items: 18_300))
        }
    }
}
