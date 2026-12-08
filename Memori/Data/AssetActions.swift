import Photos
import SwiftUI

/// Favorite state that survives PHAsset being an immutable snapshot.
@Observable
final class AssetActions {
    private var favoriteOverrides: [String: Bool] = [:]
    var lastError: String?
    private let game: GameStore
    private let toasts: ToastCenter
    private static let syncNoticeKey = "likeSyncNoticeShown"

    init(game: GameStore, toasts: ToastCenter) {
        self.game = game
        self.toasts = toasts
    }

    func isFavorite(_ asset: PHAsset) -> Bool {
        favoriteOverrides[asset.localIdentifier] ?? asset.isFavorite
    }

    func toggleFavorite(_ asset: PHAsset) {
        let id = asset.localIdentifier
        let value = !isFavorite(asset)
        favoriteOverrides[id] = value
        Haptics.keep()
        if value {
            game.recordLike()
            if !UserDefaults.standard.bool(forKey: Self.syncNoticeKey) {
                UserDefaults.standard.set(true, forKey: Self.syncNoticeKey)
                toasts.show("♥ Likes sync with Favorites in Photos")
            }
        }
        Task {
            do {
                try await PhotoLibraryService.setFavorite(id, value)
            } catch {
                favoriteOverrides[id] = !value
                lastError = error.localizedDescription
            }
        }
    }
}
