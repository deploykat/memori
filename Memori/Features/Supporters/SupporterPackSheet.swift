import SwiftUI

/// The Supporter Pack offer opened from the locks (icons, galaxy star, and videos when `videosNeedPack`): price, buy, restore.
struct SupporterPackSheet: View {
    @Environment(SupporterStore.self) private var supporter
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var buying = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.fill").font(.system(size: 44)).foregroundStyle(theme.accent)
            Text("Supporter Pack").font(theme.headline(.title2).bold()).foregroundStyle(theme.text)
            Button {
                buying = true
                Task {
                    _ = await supporter.purchase()
                    buying = false
                }
            } label: {
                Text(supporter.product?.displayPrice ?? "—")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(buying)
            .accessibilityIdentifier("pack.buy")
            Button("Restore Purchases") { Task { await supporter.restore() } }
                .accessibilityIdentifier("pack.restore")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackground() }
        .presentationDetents([.medium])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pack.sheet")
        .task { await supporter.load() }
        .onChange(of: supporter.isSupporter) { _, owned in if owned { dismiss() } }
    }
}
