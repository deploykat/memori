import Foundation

/// Remembers which album each swiped asset was filed into, so the filing can be undone.
public struct AlbumLog: Codable, Equatable, Sendable {
    public private(set) var entries: [String: String] = [:]   // assetLocalID -> albumLocalID

    public init() {}

    public mutating func record(asset: String, album: String) {
        entries[asset] = album
    }

    /// Forgets the asset and returns the album it was filed into, if any.
    @discardableResult
    public mutating func remove(asset: String) -> String? {
        entries.removeValue(forKey: asset)
    }

    /// Number of distinct albums that have at least one asset filed into them.
    public var albumsFilled: Int {
        Set(entries.values).count
    }
}

/// Most-recently-used album ids, newest first.
public enum RecentAlbums {
    public static let limit = 5

    public static func push(_ id: String, into list: [String]) -> [String] {
        Array(([id] + list.filter { $0 != id }).prefix(limit))
    }
}
