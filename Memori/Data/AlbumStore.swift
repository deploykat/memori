import Foundation
import MemoriKit

/// Which album each swiped photo was filed into (so undo can take it back out) and the recently used albums.
/// Saved as JSON in UserDefaults.
@Observable
final class AlbumStore {
    private(set) var log: AlbumLog
    /// Recently used album ids, newest first.
    private(set) var recent: [String]

    static let logKey = "memori.albumLog"
    static let recentKey = "memori.albumRecent"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if defaults.bool(forKey: "debugResetData") {
            defaults.removeObject(forKey: Self.logKey)
            defaults.removeObject(forKey: Self.recentKey)
        }
        #endif
        log = defaults.data(forKey: Self.logKey).flatMap { try? JSONDecoder().decode(AlbumLog.self, from: $0) } ?? AlbumLog()
        recent = defaults.data(forKey: Self.recentKey).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
    }

    /// Notes that `asset` now sits in `album` and moves that album to the front of the recent list.
    func filed(asset: String, album: String) {
        log.record(asset: asset, album: album)
        recent = RecentAlbums.push(album, into: recent)
        save()
    }

    /// Adds the photo to the Photos album and records it. Throws if Photos refused.
    func file(asset: String, into album: PhotoLibraryService.Album) async throws {
        try await PhotoLibraryService.add(asset, toAlbum: album.id)
        filed(asset: asset, album: album.id)
    }

    func isFiled(_ asset: String) -> Bool { log.entries[asset] != nil }

    /// Forgets the filing and takes the photo back out of the Photos album.
    /// Returns false (and keeps the filing) if Photos refused.
    @discardableResult
    func unfile(asset: String) async -> Bool {
        guard let album = log.remove(asset: asset) else { return true }
        save()
        do {
            try await PhotoLibraryService.remove(asset, fromAlbum: album)
            return true
        } catch {
            filed(asset: asset, album: album)
            return false
        }
    }

    /// Deleted photos leave every album with them; only the log needs to forget them.
    func forget(assets: [String]) {
        var changed = false
        for id in assets where log.remove(asset: id) != nil { changed = true }
        if changed { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(log) { defaults.set(data, forKey: Self.logKey) }
        if let data = try? JSONEncoder().encode(recent) { defaults.set(data, forKey: Self.recentKey) }
    }
}
