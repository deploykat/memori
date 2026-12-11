import Foundation

/// Photos the user has seen in a deck, newest first, so a photo swiped past can be found again.
/// Seeing a photo again moves it to the front; the oldest drop off past `limit`.
public struct SeenHistory: Codable, Equatable, Sendable {
    public static let limit = 500

    public private(set) var ids: [String] = []

    public init(ids: [String] = []) {
        self.ids = Array(Self.unique(ids).prefix(Self.limit))
    }

    public mutating func push(_ id: String) {
        if ids.first == id { return }
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
        if ids.count > Self.limit { ids.removeLast(ids.count - Self.limit) }
    }

    public mutating func clear() { ids = [] }

    /// History split for the Keep / Delete tabs, both newest first. Photos only seen (not swiped yet) are
    /// still in the library, so they go with Keep; Delete is what was swiped left.
    public func split(deleted: Set<String>) -> (keep: [String], delete: [String]) {
        (ids.filter { !deleted.contains($0) }, ids.filter { deleted.contains($0) })
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
}
