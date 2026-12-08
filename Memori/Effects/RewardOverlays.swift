import SwiftUI
import MemoriKit

/// Shows queued achievement toasts one at a time.
struct RewardOverlays: View {
    @Environment(GameStore.self) private var game
    @State private var current: Achievement?

    var body: some View {
        ZStack {
            VStack {
                if let a = current {
                    AchievementToast(achievement: a)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
            }
            .padding(.top, 8)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: current?.id)
        .task(id: game.toastQueue.first?.id) { await showNextToast() }
    }

    private func showNextToast() async {
        guard current == nil, let next = game.toastQueue.first else { return }
        current = next
        Haptics.success()
        try? await Task.sleep(for: .seconds(2.2))
        current = nil
        try? await Task.sleep(for: .milliseconds(350))
        if !game.toastQueue.isEmpty { game.toastQueue.removeFirst() }
    }
}

/// A small paper card: serif title, amber symbol, thin print border.
struct AchievementToast: View {
    let achievement: Achievement
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: achievement.symbol)
                .font(.title2)
                .foregroundStyle(theme.amber)
                .symbolEffect(.bounce, value: achievement.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.title).font(theme.headline(.headline)).foregroundStyle(theme.text)
                Text(achievement.detail).font(.subheadline).foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.cardCorner))
        .overlay(RoundedRectangle(cornerRadius: theme.cardCorner).strokeBorder(theme.secondary.opacity(0.3), lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        .padding(.horizontal, 16)
    }
}
