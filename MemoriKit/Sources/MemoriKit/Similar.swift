import Foundation

public enum BestPicker {
    public struct Candidate: Sendable {
        public let id: String
        public let isFavorite: Bool
        public let pixels: Int
        public let bytes: Int64
        public let date: Date

        public init(id: String, isFavorite: Bool, pixels: Int, bytes: Int64, date: Date) {
            self.id = id
            self.isFavorite = isFavorite
            self.pixels = pixels
            self.bytes = bytes
            self.date = date
        }
    }

    /// The photo to keep: favorite → most pixels → largest file → newest.
    public static func best(_ candidates: [Candidate]) -> String? {
        candidates.max { a, b in
            (a.isFavorite ? 1 : 0, a.pixels, a.bytes, a.date) < (b.isFavorite ? 1 : 0, b.pixels, b.bytes, b.date)
        }?.id
    }
}

/// "Similar" photos: the same moment shot a few times (not near-identical copies, which are Duplicates).
/// Uses the same feature prints with a looser distance and a longer time gap.
public enum SimilarGrouper {
    public struct Item: Sendable {
        public let id: String
        public let date: Date
        public let pixelWidth: Int
        public let pixelHeight: Int

        public init(id: String, date: Date, pixelWidth: Int, pixelHeight: Int) {
            self.id = id
            self.date = date
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
        }
    }

    /// Feature-print distance below which two photos count as similar. Not tuned on a real library yet.
    public static let threshold: Float = 0.6
    /// Max time between one member and the next.
    public static let window: TimeInterval = 300
    /// Bigger groups are split, so a whole event can't become one group.
    public static let maxSize = 12

    /// Groups `items` (sorted by date). A photo joins the open group when it's within `window` of the last
    /// member and close to both the last member and the group's first photo (no chaining across an event).
    public static func group(_ items: [Item], distance: (Int, Int) -> Float?) -> [[String]] {
        func close(_ a: Int, _ b: Int) -> Bool { distance(a, b).map { $0 < threshold } ?? false }
        var out: [[String]] = []
        var current: [Int] = []
        func flush() {
            if current.count >= 2 { out.append(current.map { items[$0].id }) }
            current = []
        }
        for i in items.indices {
            if let anchor = current.first, let last = current.last,
               current.count < maxSize,
               items[i].date.timeIntervalSince(items[last].date) <= window,
               close(last, i), anchor == last || close(anchor, i) {
                current.append(i)
            } else {
                flush()
                current = [i]
            }
        }
        flush()
        return out
    }

    public enum Fold: Equatable {
        /// Add the ids to the existing group at this index.
        case extend(Int, [String])
        /// Store as a new group.
        case insert([String])
        case skip
    }

    /// How a group found in one scan chunk joins the stored groups: overlapping groups are folded together
    /// while they stay within `maxSize`; past that, only the new photos form their own group.
    public static func fold(_ found: [String], into existing: [Set<String>]) -> Fold {
        let ids = Set(found)
        guard let i = existing.firstIndex(where: { !$0.isDisjoint(with: ids) }) else {
            return found.count >= 2 ? .insert(found) : .skip
        }
        let union = existing[i].union(ids)
        if union.count == existing[i].count { return .skip }
        if union.count <= maxSize { return .extend(i, union.sorted()) }
        let rest = found.filter { !existing[i].contains($0) }
        return rest.count >= 2 ? .insert(rest) : .skip
    }
}
