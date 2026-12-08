import Photos
import SwiftUI
import MemoriKit

/// Photos-style bottom bar for the deck: delete · (Like · Album · Share · Info) · keep.
/// Acts on the top card; owns the Info, share and video-edit sheets (Compress/Trim/Split open from Info).
struct DeckActionBar: View {
    /// The card on top, nil while the deck is empty.
    let card: Card?
    let onDelete: () -> Void
    let onKeep: () -> Void
    let onAlbum: () -> Void
    /// A video edit started in the background; the original is swiped away as a delete.
    let onEditStarted: () -> Void
    /// Hide was tapped in the Info sheet for the top card.
    let onHide: () -> Void
    /// Set by the deck when the top card is swiped up; the bar opens the share sheet for it and clears this.
    @Binding var shareRequest: Card?

    @Environment(AssetActions.self) private var actions
    @Environment(GameStore.self) private var game
    @Environment(\.theme) private var theme
    @State private var infoCard: Card?
    /// The card the Info sheet was opened for, still known after the sheet clears `infoCard`.
    @State private var infoFor: Card?
    @State private var pendingEdit: VideoEdit?
    @State private var edit: EditRequest?
    @State private var sharePayload: SharePayload?
    @State private var isPreparingShare = false

    struct EditRequest: Identifiable {
        let kind: VideoEdit
        let asset: PHAsset
        var id: String { kind.rawValue + asset.localIdentifier }
    }

    var body: some View {
        HStack(spacing: 0) {
            endButton("xmark", tint: theme.deleteTint, id: "deleteButton", label: "Delete", action: onDelete)
                .coachAnchor(.trashSafe)
            Spacer(minLength: 8)
            capsule
            Spacer(minLength: 8)
            endButton("checkmark", tint: theme.keepTint, id: "keepButton", label: "Keep", action: onKeep)
        }
        .padding(.horizontal, 16)
        .disabled(card == nil)
        // Fetching the full photo/video (maybe from iCloud) can take a moment before the share sheet opens:
        // a small spinner floats above the bar so the app doesn't look frozen.
        .overlay(alignment: .top) {
            if isPreparingShare {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.text)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .offset(y: -54)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    .accessibilityIdentifier("share.preparing")
            }
        }
        .animation(.easeOut(duration: 0.18), value: isPreparingShare)
        .sheet(item: $infoCard, onDismiss: {
            if let kind = pendingEdit, let asset = infoFor?.asset { edit = EditRequest(kind: kind, asset: asset) }
            pendingEdit = nil
        }) { card in
            InfoSheet(asset: card.asset, onShare: { share(card.asset) }, onEdit: { pendingEdit = $0 }, onHide: onHide)
        }
        .sheet(item: $edit) { request in
            switch request.kind {
            case .compress: CompressSheet(asset: request.asset, onStarted: onEditStarted)
            case .trim: TrimSheet(asset: request.asset, onStarted: onEditStarted)
            case .split: SplitSheet(asset: request.asset, onStarted: onEditStarted)
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items, onCompleted: { game.recordShared() })
                .presentationDetents([.medium, .large])
        }
        .onChange(of: shareRequest?.id) { _, id in
            guard id != nil, let request = shareRequest else { return }
            shareRequest = nil
            share(request.asset)
        }
    }

    private var capsule: some View {
        HStack(spacing: 0) {
            let fav = card.map { actions.isFavorite($0.asset) } ?? false
            icon(fav ? "heart.fill" : "heart", tint: fav ? theme.accent : theme.text, id: "rail.favorite",
                 label: fav ? "Unlike" : "Like") {
                if let card { actions.toggleFavorite(card.asset) }
            }
            icon("rectangle.stack.badge.plus", tint: theme.albumTint, id: "tally.album", label: "Album", action: onAlbum)
            icon(isPreparingShare ? "hourglass" : "square.and.arrow.up", tint: theme.text, id: "rail.share", label: "Share") {
                if let card { share(card.asset) }
            }
            .coachAnchor(.share)
            icon("info.circle", tint: theme.text, id: "rail.info", label: "Info") {
                infoFor = card
                infoCard = card
            }
        }
        .padding(.horizontal, 6)
        .background(theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.text.opacity(0.08)))
    }

    private func iconLabel(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 42, height: 46)
            .contentShape(Rectangle())
            .contentTransition(.symbolEffect(.replace))
    }

    private func icon(_ symbol: String, tint: Color, id: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { iconLabel(symbol, tint: tint) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
            .accessibilityLabel(label)
    }

    private func endButton(_ symbol: String, tint: Color, id: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 50, height: 50)
                .background(theme.surface, in: Circle())
                .background(tint.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
    }

    private func share(_ asset: PHAsset) {
        guard !isPreparingShare else { return }
        isPreparingShare = true
        Task {
            async let caption = ShareCaptionBuilder.caption(for: asset)
            if let file = await ShareLoader.fileURL(for: asset) {
                sharePayload = SharePayload(file: file, caption: await caption)
            }
            isPreparingShare = false
        }
    }
}
