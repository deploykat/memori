import SwiftUI
import MemoriKit
import Photos

/// End of the intro: picks a category at random, builds its deck, flips a print to reveal the deck's first photo
/// (the one you'll swipe first) with the category name, and opens that same deck. Closing it lands on Home.
struct FirstMemoryView: View {
    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(OnboardingState.self) private var onboarding
    @Environment(\.theme) private var theme
    @State private var source: DeckSource?
    /// The deck the reveal shows and "Let's go" opens, so its top card is the revealed photo.
    @State private var deck: DeckModel?
    @State private var photo: UIImage?
    @State private var revealed = false
    @State private var path: [DeckSource] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 36) {
                Spacer(minLength: 0)
                Text("Your first memory is…")
                    .font(theme.headline(.title2))
                    .foregroundStyle(theme.secondary)
                    .accessibilityIdentifier("firstMemory.title")
                RevealCard(source: source, asset: deck?.cards.first?.asset, photo: photo, revealed: revealed)
                status
                Spacer(minLength: 0)
                Button(action: go) {
                    Text("Let's go").font(theme.headline(.headline)).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!revealed)
                .accessibilityIdentifier("firstMemory.go")
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .background { ThemeBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DeckSource.self) {
                SwipeDeckView(source: $0, title: $0.title, preloaded: $0 == deck?.source ? deck : nil)
            }
        }
        // Re-checked when indexing starts or ends: a fresh install has no months until the first index.
        .task(id: library.isIndexing) { await pickIfReady() }
        .task(id: source) {
            guard let source, !revealed else { return }
            let started = Date.now
            let built = await DeckModel.make(source: source, library: library, reviews: reviews, game: game)
            guard !Task.isCancelled else { return }
            deck = built
            // Wait for the top photo (the fast preview is enough) so the flip shows it, not a blank print.
            if let first = built.cards.first?.asset {
                for await image in ImagePipeline.shared.images(for: first) {
                    photo = image
                    break
                }
            }
            // Keep the face-down print up for a beat even when everything loaded instantly.
            let wait = 0.9 - Date.now.timeIntervalSince(started)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.8, dampingFraction: 0.78)) { revealed = true }
            // Keep the sharper image arriving after the preview.
            if let first = built.cards.first?.asset {
                for await image in ImagePipeline.shared.images(for: first) { photo = image }
            }
        }
        .onChange(of: path) { _, now in
            if now.isEmpty { onboarding.finish() }
        }
    }

    /// What it's waiting for, until the flip. A fresh install indexes the whole library first, which can take a while.
    private var status: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !revealed)
            Text(library.isIndexing ? "Scanning your photos…" : "Finding a memory…")
                .contentTransition(.opacity)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(theme.secondary)
        .opacity(revealed ? 0 : 1)
        .animation(.easeInOut(duration: 0.3), value: library.isIndexing)
        .animation(.easeInOut(duration: 0.3), value: revealed)
        .accessibilityIdentifier("firstMemory.status")
    }

    private func pickIfReady() async {
        guard source == nil else { return }
        if library.months.isEmpty {
            if library.isIndexing { return }
            // Indexing may not have started yet; give it a moment before treating the library as empty.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, !library.isIndexing, source == nil else { return }
        }
        var months = library.months.map { ($0.key, $0.assetIDs.count - $0.reviewedCount(in: reviews.reviewed)) }
        var onThisDay = await library.unreviewedCount(for: .onThisDay, reviewed: reviews.reviewed)
        guard !Task.isCancelled, source == nil else { return }
        // A first deck of one or two photos ends before it teaches anything; prefer fuller ones when there are any.
        let enough = 5
        if onThisDay >= enough || months.contains(where: { $0.1 >= enough }) {
            months = months.filter { $0.1 >= enough }
            if onThisDay < enough { onThisDay = 0 }
        }
        var rng = SystemRandomNumberGenerator()
        let choice = FirstMemory.pick(onThisDayCount: onThisDay, months: months, using: &rng)
        source = switch choice {
        case .onThisDay: .onThisDay
        case .month(let key): .month(key)
        case .random: .random
        }
    }

    private func go() {
        guard let source else { return }
        // No photos to show (empty or denied library): skip straight to Home.
        guard !library.months.isEmpty else { return onboarding.finish() }
        onboarding.markDone()
        path = [source]
    }
}

/// A face-down print that flips over to show the first photo of the picked category, with its name.
private struct RevealCard: View {
    let source: DeckSource?
    let asset: PHAsset?
    let photo: UIImage?
    let revealed: Bool
    @Environment(\.theme) private var theme

    private let width: CGFloat = 290

    var body: some View {
        ZStack {
            back
                .opacity(revealed ? 0 : 1)
                .rotation3DEffect(.degrees(revealed ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            front
                .opacity(revealed ? 1 : 0)
                .rotation3DEffect(.degrees(revealed ? 0 : -180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        }
        .rotationEffect(.degrees(revealed ? -2 : 3))
        .shadow(color: Color(hex: 0x3B2A20).opacity(0.2), radius: 10, y: 5)
    }

    /// The paper back of a print, with a faded stamp.
    private var back: some View {
        RoundedRectangle(cornerRadius: theme.cardCorner)
            .fill(theme.surface)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 40))
                        .symbolEffect(.pulse, options: .repeating, isActive: !revealed)
                    Text("Memori").font(theme.headline(.title3).italic())
                }
                .foregroundStyle(theme.secondary.opacity(0.6))
            }
            .overlay(RoundedRectangle(cornerRadius: theme.cardCorner - 2).strokeBorder(theme.amber.opacity(0.35), lineWidth: 1)
                .padding(theme.printBorder))
            .frame(width: width)
    }

    private var front: some View {
        PhotoPrint(asset: photo == nil ? nil : asset) {
            if let photo {
                // The deck's first photo, with the category name over a soft shade at the bottom.
                Image(uiImage: photo).resizable().scaledToFill()
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 8) {
                            Image(systemName: symbol)
                            Text(source?.title ?? "").lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .font(theme.headline(.title3).bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                    }
            } else {
                LinearGradient(colors: [theme.amber.opacity(0.9), theme.accent.opacity(0.8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        VStack(spacing: 14) {
                            Image(systemName: symbol).font(.system(size: 44))
                            Text(source?.title ?? "")
                                .font(theme.headline(.title).bold())
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.6)
                                .padding(.horizontal, 12)
                        }
                        .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: width)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("firstMemory.reveal")
    }

    private var symbol: String {
        switch source {
        case .onThisDay: "clock.arrow.circlepath"
        case .month: "calendar"
        default: "shuffle"
        }
    }
}
