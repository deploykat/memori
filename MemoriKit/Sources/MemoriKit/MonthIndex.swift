import Foundation

public struct MonthBucket: Identifiable, Sendable, Codable {
    public let key: MonthKey
    public let assetIDs: [String]
    public var id: MonthKey { key }

    public init(key: MonthKey, assetIDs: [String]) {
        self.key = key
        self.assetIDs = assetIDs
    }

    public func reviewedCount(in reviewed: Set<String>) -> Int {
        assetIDs.reduce(0) { $0 + (reviewed.contains($1) ? 1 : 0) }
    }

    public func isCleared(in reviewed: Set<String>) -> Bool {
        assetIDs.allSatisfy(reviewed.contains)
    }
}

public enum MonthIndex {
    /// Groups items into months, newest month first; ids keep input order within a month.
    public static func build(_ items: some Sequence<(String, Date)>, calendar: Calendar = .current) -> [MonthBucket] {
        var groups: [MonthKey: [String]] = [:]
        for (id, date) in items {
            let c = calendar.dateComponents([.year, .month], from: date)
            groups[MonthKey(year: c.year!, month: c.month!), default: []].append(id)
        }
        return groups
            .map { MonthBucket(key: $0.key, assetIDs: $0.value) }
            .sorted { $0.key > $1.key }
    }

    /// Updates an index in place of a full rebuild: drops `removed` ids, files `inserted` under their month,
    /// and removes months that end up empty. Newest month first, like `build`.
    public static func apply(_ buckets: [MonthBucket], removed: Set<String>, inserted: some Sequence<(String, Date)>,
                             calendar: Calendar = .current) -> [MonthBucket] {
        var groups: [MonthKey: [String]] = [:]
        for b in buckets {
            groups[b.key] = removed.isEmpty ? b.assetIDs : b.assetIDs.filter { !removed.contains($0) }
        }
        for (id, date) in inserted {
            let c = calendar.dateComponents([.year, .month], from: date)
            groups[MonthKey(year: c.year!, month: c.month!), default: []].append(id)
        }
        return groups
            .filter { !$0.value.isEmpty }
            .map { MonthBucket(key: $0.key, assetIDs: $0.value) }
            .sorted { $0.key > $1.key }
    }

    public static func isYearCleared(_ year: Int, buckets: [MonthBucket], reviewed: Set<String>) -> Bool {
        let months = buckets.filter { $0.key.year == year }
        return !months.isEmpty && months.allSatisfy { $0.isCleared(in: reviewed) }
    }
}
