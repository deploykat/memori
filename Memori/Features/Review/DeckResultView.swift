import StoreKit
import SwiftUI
import MemoriKit

/// "758.8 MB saved" screen shown after confirming a deck.
struct DeckResultView: View {
    @Environment(\.theme) private var theme
    let title: String
    let result: DeckResult
    let onClose: () -> Void
    var redo: RedoTarget? = nil
    var onRedo: () -> Void = {}

    @Environment(GameStore.self) private var game
    @Environment(\.requestReview) private var requestReview
    @State private var appeared = false
    @State private var shownAt = Date.now
    @State private var countUpDone = false

    var body: some View {
        ZStack {
            ThemeBackground()

            VStack(spacing: 28) {
                HStack(spacing: 4) {
                    Spacer()
                    if let redo {
                        RedoButton(target: redo, title: title, onDone: onRedo) {
                            Image(systemName: $0).font(.title2.weight(.semibold)).foregroundStyle(theme.text)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.title2.weight(.semibold)).foregroundStyle(theme.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("result.close")
                }
                Spacer()

                Text(title).font(theme.headline(.title3).bold())
                VStack(spacing: 4) {
                    TimelineView(.animation(paused: countUpDone)) { tl in
                        // Count up from 0 over ~1 s, easing out.
                        let p = min(1, tl.date.timeIntervalSince(shownAt) / 1.0)
                        let eased = 1 - pow(1 - p, 3)
                        let saved = Bytes.parts(Int64(Double(result.bytesFreed) * eased))
                        HStack(alignment: .lastTextBaseline, spacing: 2) {
                            Text(saved.number)
                                .font(.system(size: 84, weight: .bold, design: .serif).monospacedDigit())
                            Text(saved.unit).font(.system(size: 40, weight: .semibold, design: .serif))
                        }
                    }
                    .scaleEffect(appeared ? 1 : 0.6)
                    .opacity(appeared ? 1 : 0)
                    Text("saved").font(theme.headline(.title3)).foregroundStyle(theme.secondary)
                }

                HStack(spacing: 16) {
                    statCard("\(result.deleted)", "DELETED", "trash", theme.deleteTint)
                    statCard("\(result.kept)", "KEEP", "checkmark", theme.keepTint)
                }

                Text("\(Bytes.format(game.state.bytesFreed)) saved all-time").font(theme.headline(.body)).italic()
                    .foregroundStyle(theme.secondary)

                Spacer()
                Button(action: onClose) {
                    Text("Return Home").font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                        .background(theme.accent, in: Capsule())
                }
                .accessibilityIdentifier("result.home")
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 24)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            try? await Task.sleep(for: .seconds(1.1))
            countUpDone = true
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { askForRatingIfDue() }
        }
        .onAppear {
            shownAt = .now
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.1)) { appeared = true }
            // Rumble while the freed-space number counts up.
            if result.deleted > 0 { Haptics.deleteConfirmed(duration: 1.0) } else { Haptics.success() }
        }
    }

    /// The App Store rating prompt after a big clean-up; never on TestFlight, once per app version.
    private func askForRatingIfDue() {
        #if DEBUG
        // Development builds always show the prompt, which would cover this screen in UI tests.
        guard UserDefaults.standard.bool(forKey: "debugReviewPrompt") else { return }
        #endif
        let defaults = UserDefaults.standard
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard ReviewPrompt.shouldAsk(bytesFreed: result.bytesFreed, deleted: result.deleted,
                                     // The receipt check also covers a TestFlight launch where AppTransaction failed (offline).
                                     isBeta: defaults.bool(forKey: SettingKey.betaBuild)
                                        || Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt",
                                     lastAskedVersion: defaults.string(forKey: SettingKey.reviewAskedVersion),
                                     currentVersion: version) else { return }
        defaults.set(version, forKey: SettingKey.reviewAskedVersion)
        requestReview()
    }

    private func statCard(_ value: String, _ label: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            Text(value).font(.system(size: 44, weight: .bold, design: .serif)).foregroundStyle(tint)
            Label(label, systemImage: symbol).font(.headline).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.3)))
    }
}
