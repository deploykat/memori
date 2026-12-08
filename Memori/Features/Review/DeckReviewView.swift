import Photos
import SwiftUI
import MemoriKit

/// What a finished (or exited) deck produced, shown on the result screen.
struct DeckResult: Equatable {
    var bytesFreed: Int64
    var kept: Int
    var deleted: Int
}

/// Last look at this session's keep/delete choices before anything is removed from the library.
struct DeckReviewView: View {
    @Environment(\.theme) private var theme
    let records: [ReviewRecord]
    let onConfirmed: (DeckResult) -> Void
    let onLater: () -> Void

    @Environment(PhotoLibraryService.self) private var library
    @Environment(ReviewStore.self) private var reviews
    @Environment(GameStore.self) private var game
    @Environment(AlbumStore.self) private var albumStore

    @State private var tab: Decision = .delete
    @State private var isDeleting = false
    @State private var errorText: String?
    @AppStorage(SettingKey.showFileSizes) private var showSizes = true

    private var toDelete: [ReviewRecord] { records.filter { $0.decision == .delete && $0.deletedAt == nil } }
    private var toKeep: [ReviewRecord] { records.filter { $0.decision == .keep } }
    private var deleteBytes: Int64 { toDelete.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                Text("DELETE (\(toDelete.count))").tag(Decision.delete)
                Text("KEEP (\(toKeep.count))").tag(Decision.keep)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            Text("Tap a photo to move it to the other side")
                .font(.footnote).foregroundStyle(theme.secondary)

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 3)], spacing: 3) {
                    ForEach(tab == .delete ? toDelete : toKeep, id: \.assetID) { record in
                        ReviewThumb(assetID: record.assetID, decision: record.decision)
                            .accessibilityElement()
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("review.thumb")
                            .onTapGesture {
                                Haptics.threshold()
                                withAnimation(.snappy) {
                                    game.flip(from: record.decision)
                                    reviews.flip(record)
                                }
                            }
                    }
                }
            }

            VStack(spacing: 10) {
                Button { Task { await confirm() } } label: {
                    HStack {
                        if isDeleting { ProgressView().tint(.white) }
                        Text(toDelete.isEmpty ? "Confirm" : "Confirm · Delete \(toDelete.count)" + (showSizes ? " · \(Bytes.format(deleteBytes))" : ""))
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(toDelete.isEmpty ? theme.keepTint : theme.deleteTint)
                .disabled(isDeleting)
                .accessibilityIdentifier("review.confirm")

                Button("Later (keep in Trash)", action: onLater)
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .background { ThemeBackground() }
        .navigationTitle("Review")
        .alert("Couldn't Delete", isPresented: .constant(errorText != nil)) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
        .task {
            await reviews.measureMissingSizes()
            if toDelete.isEmpty { tab = .keep }
        }
    }

    private func confirm() async {
        isDeleting = true
        // A video still being trimmed/compressed reads the original; wait, and skip any whose edit failed.
        let failedEdits = await EditJobs.shared.waitForEdits(of: toDelete.map(\.assetID))
        isDeleting = false
        let deleting = toDelete.filter { !failedEdits.contains($0.assetID) }
        let kept = toKeep.count + failedEdits.count
        guard !deleting.isEmpty else {
            onConfirmed(DeckResult(bytesFreed: 0, kept: kept, deleted: 0))
            return
        }
        isDeleting = true
        defer { isDeleting = false }
        let ids = deleting.map(\.assetID)
        do {
            switch try await library.delete(ids: ids) {
            case .cancelled:
                return
            case .deleted:
                let bytes = deleting.reduce(Int64(0)) { $0 + $1.bytes }
                game.confirmDeletion(deleting)
                reviews.markDeleted(deleting)
                albumStore.forget(assets: ids) // deleting the photo already took it out of its albums
                onConfirmed(DeckResult(bytesFreed: bytes, kept: kept, deleted: deleting.count))
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct ReviewThumb: View {
    @Environment(\.theme) private var theme
    let assetID: String
    let decision: Decision
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        theme.surface
            .aspectRatio(1, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .overlay(alignment: .topTrailing) {
                Image(systemName: decision == .delete ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, decision.tint(theme))
                    .padding(5)
            }
            .task(id: assetID) {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
                let side = 120 * scale
                for await img in ImagePipeline.shared.images(for: asset, thumbnail: CGSize(width: side, height: side)) { image = img }
            }
    }
}
