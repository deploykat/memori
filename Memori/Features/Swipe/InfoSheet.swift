import AVFoundation
import ImageIO
import Photos
import SwiftUI
import MemoriKit

struct InfoSheet: View {
    @Environment(\.theme) private var theme
    let asset: PHAsset
    let onShare: () -> Void
    var onEdit: (VideoEdit) -> Void = { _ in }
    var onHide: () -> Void = {}

    @Environment(AssetActions.self) private var actions
    @Environment(\.dismiss) private var dismiss
    @Environment(GameStore.self) private var game

    @State private var bytes: Int64?
    @State private var device: String?
    /// What the album tile says after a pick, and whether it worked.
    @State private var albumNote: (text: String, ok: Bool)?
    @State private var pickingAlbum = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Information", systemImage: "info.circle.fill").font(theme.headline(.headline))
                LazyVGrid(columns: columns, spacing: 12) {
                    infoTile("Size", "photo", bytes.map(Bytes.format) ?? "…")
                    infoTile("Created", "calendar", asset.creationDate?.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(.appEnglish)) ?? "—")
                }
                infoTile("Device", "iphone", device ?? "…")

                Label("Quick Actions", systemImage: "bolt.fill").font(theme.headline(.headline)).padding(.top, 8)
                LazyVGrid(columns: columns, spacing: 12) {
                    if asset.mediaType == .video {
                        actionTile("Compress", "arrow.down.right.and.arrow.up.left") {
                            onEdit(.compress)
                            dismiss()
                        }
                        .accessibilityIdentifier("info.compress")
                        actionTile("Trim", "timeline.selection") {
                            onEdit(.trim)
                            dismiss()
                        }
                        .accessibilityIdentifier("info.trim")
                        if SplitPoint.canSplit(duration: asset.duration) {
                            actionTile("Split", "scissors") {
                                onEdit(.split)
                                dismiss()
                            }
                            .accessibilityIdentifier("info.split")
                        }
                    }
                    actionTile(actions.isFavorite(asset) ? "Remove Favorite" : "Add to Favorites", actions.isFavorite(asset) ? "heart.fill" : "heart") {
                        actions.toggleFavorite(asset)
                    }
                    actionTile(albumNote?.text ?? "Add to Album",
                               albumNote.map { $0.ok ? "checkmark" : "exclamationmark.triangle" } ?? "rectangle.stack.badge.plus") {
                        pickingAlbum = true
                    }
                    .accessibilityIdentifier("info.addToAlbum")
                    actionTile("Share", "square.and.arrow.up") {
                        dismiss()
                        onShare()
                    }
                    actionTile("Hide", "eye.slash") {
                        dismiss()
                        onHide()
                    }
                    .accessibilityIdentifier("info.hide")
                }
            }
            .padding()
            .foregroundStyle(theme.text)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(theme.background)
        .sheet(isPresented: $pickingAlbum) {
            AlbumPickerSheet(asset: asset,
                             onFiled: { albumNote = ("Added to \($0.title)", true) },
                             onFailed: { albumNote = ("Couldn't add to \($0.title)", false) })
        }
        .task {
            bytes = await AssetSize.bytes(for: [asset.localIdentifier])[asset.localIdentifier]
            device = await DeviceInfo.model(of: asset) ?? "Unknown"
        }
    }

    private func infoTile(_ title: String, _ symbol: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(theme.secondary)
            Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.secondary.opacity(0.3)))
    }

    private func actionTile(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { tileLabel(title, symbol) }
            .buttonStyle(.plain)
    }

    private func tileLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(theme.accent).contentTransition(.symbolEffect(.replace))
            Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 86)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}

enum DeviceInfo {
    /// Camera/device model from EXIF (photos) or QuickTime metadata (videos).
    @concurrent
    nonisolated static func model(of asset: PHAsset) async -> String? {
        if asset.mediaType == .video {
            let opts = PHVideoRequestOptions()
            opts.isNetworkAccessAllowed = false
            let av: AVAsset? = await withCheckedContinuation { cont in
                PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { av, _, _ in
                    nonisolated(unsafe) let av = av
                    cont.resume(returning: av)
                }
            }
            guard let av, let items = try? await av.load(.metadata) else { return nil }
            let make = items.first { $0.identifier == .quickTimeMetadataMake }
            let model = items.first { $0.identifier == .quickTimeMetadataModel }
            let parts = [try? await make?.load(.stringValue), try? await model?.load(.stringValue)].compactMap { $0 ?? nil }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        let opts = PHImageRequestOptions()
        opts.isNetworkAccessAllowed = false
        let data: Data? = await withCheckedContinuation { cont in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
                cont.resume(returning: data)
            }
        }
        guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] else { return nil }
        let make = tiff[kCGImagePropertyTIFFMake] as? String
        let model = tiff[kCGImagePropertyTIFFModel] as? String
        guard let model else { return make }
        if let make, !model.hasPrefix(make) { return "\(make) \(model)" }
        return model
    }
}
