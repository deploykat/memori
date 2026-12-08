import Foundation

public enum DuplicateGrouper {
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

    /// Feature-print distance below which two photos count as near-duplicates.
    public static let threshold: Float = 0.35
    /// Only photos taken this close together are compared visually.
    public static let window: TimeInterval = 60

    /// The scan resumes from a date cursor, so photos imported later with an *older* date are missed.
    /// If the library grew by more than the photos dated after the cursor, rescan everything.
    public static func needsFullRescan(knownCount: Int, currentCount: Int, newerThanCursor: Int) -> Bool {
        knownCount > 0 && currentCount - knownCount > newerThanCursor
    }

    /// Groups `items` (sorted by date). `distance` returns nil when either item has no feature print.
    /// Returns groups of ≥ 2 ids, ordered by first appearance.
    public static func group(_ items: [Item], distance: (Int, Int) -> Float?) -> [[String]] {
        var parent = Array(items.indices)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        func union(_ a: Int, _ b: Int) {
            let (ra, rb) = (find(a), find(b))
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }

        for i in items.indices {
            var j = i + 1
            while j < items.count, items[j].date.timeIntervalSince(items[i].date) <= window {
                if let d = distance(i, j), d < threshold { union(i, j) }
                j += 1
            }
        }

        struct ExactKey: Hashable { let second: Int, w: Int, h: Int }
        var firstWithKey: [ExactKey: Int] = [:]
        for (i, item) in items.enumerated() {
            let key = ExactKey(second: Int(item.date.timeIntervalSince1970.rounded(.down)), w: item.pixelWidth, h: item.pixelHeight)
            if let first = firstWithKey[key] { union(first, i) } else { firstWithKey[key] = i }
        }

        var members: [Int: [String]] = [:]
        var order: [Int] = []
        for i in items.indices {
            let root = find(i)
            if members[root] == nil { order.append(root) }
            members[root, default: []].append(items[i].id)
        }
        return order.compactMap { members[$0]!.count >= 2 ? members[$0] : nil }
    }
}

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
    /// Feature-print distance below which two photos count as similar. Not tuned on a real library yet.
    public static let threshold: Float = 0.6
    /// Max time between one member and the next.
    public static let window: TimeInterval = 300
    /// Bigger groups are split, so a whole event can't become one group.
    public static let maxSize = 12

    /// Groups `items` (sorted by date). A photo joins the open group when it's within `window` of the last
    /// member and close to both the last member and the group's first photo (no chaining across an event).
    public static func group(_ items: [DuplicateGrouper.Item], distance: (Int, Int) -> Float?) -> [[String]] {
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

    /// True when every photo of `group` is already in one duplicate group (nothing new to show).
    public static func isCovered(_ group: [String], byDuplicates dups: [[String]]) -> Bool {
        let ids = Set(group)
        return dups.contains { ids.isSubset(of: $0) }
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
