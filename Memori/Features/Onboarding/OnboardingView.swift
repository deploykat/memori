import SwiftUI
import MemoriKit

/// Where the first-run flow is, plus which coach marks have been seen.
/// Read once from UserDefaults and kept in memory: values passed as launch arguments (UI tests) shadow
/// UserDefaults writes for the whole process, so the UI must not re-read the keys after changing them.
@Observable
final class OnboardingState {
    enum Stage { case intro, firstMemory, done }

    static let doneKey = "memori.onboarding.done"
    static let seenKey = "memori.tips.seen"

    var stage: Stage
    private(set) var seen: Set<Tip>
    /// A tip raised in the deck that shows once Home is back on screen.
    private(set) var pendingHomeTip: Tip?

    init(defaults: UserDefaults = .standard) {
        let done = defaults.bool(forKey: Self.doneKey)
        stage = done ? .done : .intro
        // Tips belong to the run after the intro; a fresh intro starts them over.
        seen = done ? Self.parse(defaults.string(forKey: Self.seenKey) ?? "") : []
    }

    static func parse(_ raw: String) -> Set<Tip> {
        Set(raw.split(separator: ",").compactMap { Tip(rawValue: String($0)) })
    }

    /// Intro's Start: the permission screen (if needed), then the first memory.
    func introFinished() { stage = .firstMemory }

    /// "Let's go": remembered right away, so quitting mid-deck doesn't replay the intro.
    func markDone() { UserDefaults.standard.set(true, forKey: Self.doneKey) }

    /// The first deck is closed (or there was nothing to show): on to Home.
    func finish() {
        markDone()
        stage = .done
    }

    /// Settings → Replay intro.
    func replay() {
        UserDefaults.standard.set(false, forKey: Self.doneKey)
        UserDefaults.standard.set("", forKey: Self.seenKey)
        seen = []
        pendingHomeTip = nil
        stage = .intro
    }

    func tip(after event: TipEvent) -> Tip? {
        var blocked = seen
        if let pendingHomeTip { blocked.insert(pendingHomeTip) }
        return Tips.next(after: event, seen: blocked)
    }

    func queueForHome(_ tip: Tip) { pendingHomeTip = tip }

    func markSeen(_ tip: Tip) {
        seen.insert(tip)
        if pendingHomeTip == tip { pendingHomeTip = nil }
        let raw = Tip.allCases.filter(seen.contains).map(\.rawValue).joined(separator: ",")
        UserDefaults.standard.set(raw, forKey: Self.seenKey)
    }
}

/// Intro shown once on first launch (and from Settings → Replay intro): pick a theme, then three short pages.
struct OnboardingView: View {
    @Environment(OnboardingState.self) private var onboarding
    @Environment(\.theme) private var theme
    @State private var page = 0

    private let pages = 4

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                IntroPage(title: "Pick your theme", detail: nil) { ThemePick() }
                    .tag(0)
                IntroPage(title: "Your photos are memories.",
                          detail: "Memori walks you through them, one at a time.") { PrintStack() }
                    .tag(1)
                IntroPage(title: "Right to keep. Left to let go.",
                          detail: nil) { GestureDemo(active: page == 2) }
                    .tag(2)
                IntroPage(title: "Free up space along the way.",
                          detail: "You review every let-go photo before anything is deleted.") { TrashArt() }
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 8) {
                ForEach(0..<pages, id: \.self) { i in
                    Circle()
                        .fill(i == page ? theme.accent : theme.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.bottom, 20)
            .accessibilityHidden(true)

            Group {
                if page < pages - 1 {
                    Button { withAnimation { page += 1 } } label: { buttonLabel("Next") }
                        .accessibilityIdentifier("onboarding.next")
                } else {
                    Button { onboarding.introFinished() } label: { buttonLabel("Start") }
                        .accessibilityIdentifier("onboarding.start")
                }
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .background { ThemeBackground() }
    }

    private func buttonLabel(_ text: String) -> some View {
        Text(text).font(theme.headline(.headline)).frame(maxWidth: .infinity).padding(.vertical, 6)
    }
}

/// First intro page: the themes side by side; picking one recolours the intro at once.
private struct ThemePick: View {
    @AppStorage(SettingKey.theme) private var themeID = Theme.defaultID
    @Environment(\.theme) private var theme

    var body: some View {
        // Same buttons as Settings → Theme.
        HStack(spacing: 10) {
            ForEach(Theme.all, id: \.id) { option in
                ThemeCard(option: option, selected: option.id == theme.id, idPrefix: "onboarding.theme") {
                    guard option.id != themeID else { return }
                    Theme.styleNavigationBars(option)
                    withAnimation(.easeInOut(duration: 0.3)) { themeID = option.id }
                }
            }
        }
        .padding(.horizontal, 24)
    }
}

private struct IntroPage<Art: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let art: Art
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            art.frame(height: 380)
            VStack(spacing: 12) {
                Text(title)
                    .font(theme.headline(.title).bold())
                    .foregroundStyle(theme.text)
                if let detail {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(theme.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
    }
}

/// Bundled sample photos for the intro (generated stock, not the user's library).
enum SamplePhotos {
    static let all = ["sample-cat", "sample-sakura", "sample-sunset", "sample-cake", "sample-ramen", "sample-road"]
}

/// A print for illustrations: paper border around a sample photo, or a warm gradient with a symbol.
struct MiniPrint: View {
    var photo: String? = nil
    var symbol = "photo"
    var tint: Color? = nil
    var width: CGFloat = 195
    @Environment(\.theme) private var theme

    var body: some View {
        PhotoPrint(asset: nil) {
            if let photo {
                Image(photo).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [(tint ?? theme.amber).opacity(0.85), theme.accent.opacity(0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    Image(systemName: symbol).font(.system(size: width / 4)).foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: width)
        .shadow(color: Color(hex: 0x3B2A20).opacity(0.18), radius: 8, y: 4)
    }
}

private struct PrintStack: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            MiniPrint(photo: "sample-road").rotationEffect(.degrees(-9)).offset(x: -60, y: 12)
            MiniPrint(photo: "sample-cake").rotationEffect(.degrees(8)).offset(x: 60, y: 8)
            MiniPrint(photo: "sample-sakura").rotationEffect(.degrees(-1))
        }
    }
}

/// Page 2: a mini print that keeps flying right (keep) and left (let go). No words on it; the album
/// swipe is taught later by the `swipeDownAlbum` coach mark.
private struct GestureDemo: View {
    let active: Bool
    @Environment(\.theme) private var theme
    @State private var step = 0
    @State private var photo = 0
    @State private var flown = false
    @State private var shown = true

    private struct Move { let x, angle: Double; let tint: Color }

    private var moves: [Move] {
        [Move(x: 240, angle: 14, tint: theme.keepTint),
         Move(x: -240, angle: -14, tint: theme.deleteTint)]
    }

    var body: some View {
        let move = moves[step]
        ZStack {
            MiniPrint(photo: SamplePhotos.all[photo % SamplePhotos.all.count], width: 210)
                .overlay {
                    // A faint wash of the decision colour, no words.
                    RoundedRectangle(cornerRadius: theme.cardCorner)
                        .fill(move.tint.opacity(flown ? 0.18 : 0))
                }
                .offset(x: flown ? move.x : 0)
                .rotationEffect(.degrees(flown ? move.angle : 0), anchor: .bottom)
                .scaleEffect(shown ? 1 : 0.9)
                .opacity(shown ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityHidden(true)
        .task(id: active) {
            guard active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation(theme.cardEntry.speed(0.6)) { flown = true }
                try? await Task.sleep(for: .milliseconds(700))
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    flown = false
                    shown = false
                    step = (step + 1) % moves.count
                    photo += 1
                }
                withAnimation(theme.cardEntry) { shown = true }
            }
        }
    }
}

private struct TrashArt: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            MiniPrint(photo: "sample-ramen", width: 170)
                .rotationEffect(.degrees(-10)).offset(x: -40, y: -20).opacity(0.75)
            Image(systemName: "trash.circle.fill")
                .font(.system(size: 118))
                .foregroundStyle(theme.surface, theme.deleteTint)
                .offset(x: 50, y: 50)
        }
    }
}
