import Foundation

/// Numbers behind the Progress tab.
public enum ProgressStats {
    public struct Week: Equatable, Sendable {
        public let start: Date
        public let bytes: Int64
    }

    public struct YearRow: Equatable, Sendable, Identifiable {
        public let year: Int
        /// Index 0 = January. nil = no photos that month; otherwise the fraction already decided.
        public let months: [Double?]
        public var id: Int { year }
    }

    /// Space freed per calendar week for the last `weeks` weeks (oldest first, empty weeks = 0).
    public static func weeklyFreed(_ deletions: [(Date, Int64)], weeks: Int, now: Date, calendar: Calendar = .current) -> [Week] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let starts = (0..<weeks).reversed().compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: thisWeek) }
        var totals = Array(repeating: Int64(0), count: starts.count)
        for (date, bytes) in deletions {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
                  let i = starts.firstIndex(of: start) else { continue }
            totals[i] += bytes
        }
        return zip(starts, totals).map { Week(start: $0, bytes: $1) }
    }

    /// One row per year (newest first) with 12 month cells.
    public static func monthGrid(_ buckets: [MonthBucket], reviewed: Set<String>) -> [YearRow] {
        let years = Set(buckets.map(\.key.year)).sorted(by: >)
        return years.map { year in
            var months = [Double?](repeating: nil, count: 12)
            for b in buckets where b.key.year == year && !b.assetIDs.isEmpty {
                months[b.key.month - 1] = Double(b.reviewedCount(in: reviewed)) / Double(b.assetIDs.count)
            }
            return YearRow(year: year, months: months)
        }
    }

    public static func clearedFraction(_ buckets: [MonthBucket], reviewed: Set<String>) -> Double {
        let total = buckets.reduce(0) { $0 + $1.assetIDs.count }
        guard total > 0 else { return 0 }
        return Double(buckets.reduce(0) { $0 + $1.reviewedCount(in: reviewed) }) / Double(total)
    }

    /// Known size of the not-yet-reviewed photos among `ids`.
    public static func estimate(_ ids: [String], sizes: [String: Int64], reviewed: Set<String>) -> Int64 {
        ids.reduce(0) { $0 + (reviewed.contains($1) ? 0 : sizes[$1] ?? 0) }
    }
}
