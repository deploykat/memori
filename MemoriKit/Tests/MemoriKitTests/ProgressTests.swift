import Foundation
import Testing
@testable import MemoriKit

@Suite struct ProgressStatsTests {
    let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day, hour: 12))! }

    @Test func weeklyFreedFillsEmptyWeeksOldestFirst() {
        let now = d(2026, 10, 7) // Wednesday
        let weeks = ProgressStats.weeklyFreed([(d(2026, 10, 6), 100), (d(2026, 10, 5), 50), (d(2026, 9, 22), 30), (d(2025, 1, 1), 999)],
                                              weeks: 4, now: now, calendar: cal)
        #expect(weeks.map(\.bytes) == [0, 30, 0, 150])
        #expect(weeks.last?.start == d(2026, 10, 5).addingTimeInterval(-12 * 3600)) // Monday 00:00
    }

    @Test func monthGridByYearNewestFirst() {
        let buckets = [
            MonthBucket(key: MonthKey(year: 2026, month: 2), assetIDs: ["a", "b"]),
            MonthBucket(key: MonthKey(year: 2025, month: 12), assetIDs: ["c", "d", "e", "f"]),
        ]
        let rows = ProgressStats.monthGrid(buckets, reviewed: ["a", "c"])
        #expect(rows.map(\.year) == [2026, 2025])
        #expect(rows[0].months[1] == 0.5)        // Feb 2026
        #expect(rows[0].months[0] == nil)        // Jan 2026: no photos
        #expect(rows[1].months[11] == 0.25)      // Dec 2025
        #expect(rows[0].months.count == 12)
    }

    @Test func overallFraction() {
        let buckets = [MonthBucket(key: MonthKey(year: 2026, month: 2), assetIDs: ["a", "b", "c", "d"])]
        #expect(ProgressStats.clearedFraction(buckets, reviewed: ["a"]) == 0.25)
        #expect(ProgressStats.clearedFraction([], reviewed: []) == 0)
    }

    @Test func estimateSkipsReviewedAndUnknownSizes() {
        let sizes: [String: Int64] = ["a": 10, "b": 20, "c": 30]
        #expect(ProgressStats.estimate(["a", "b", "c", "x"], sizes: sizes, reviewed: ["b"]) == 40)
    }
}

@Suite struct LibraryCacheTests {
    @Test func monthBucketsRoundTrip() throws {
        let buckets = [MonthBucket(key: MonthKey(year: 2026, month: 3), assetIDs: ["a", "b"])]
        let data = try JSONEncoder().encode(buckets)
        let back = try JSONDecoder().decode([MonthBucket].self, from: data)
        #expect(back.map(\.key) == buckets.map(\.key))
        #expect(back.first?.assetIDs == ["a", "b"])
    }

    @Test func detectsOlderImports() {
        // 10 known, now 15, but only 3 newer than the cursor → 2 were imported with older dates.
        #expect(DuplicateGrouper.needsFullRescan(knownCount: 10, currentCount: 15, newerThanCursor: 3))
        #expect(!DuplicateGrouper.needsFullRescan(knownCount: 10, currentCount: 13, newerThanCursor: 3))
        #expect(!DuplicateGrouper.needsFullRescan(knownCount: 10, currentCount: 8, newerThanCursor: 0)) // deletions
        #expect(!DuplicateGrouper.needsFullRescan(knownCount: 0, currentCount: 50, newerThanCursor: 50)) // first scan
    }
}

@Suite struct IncrementalMonthIndexTests {
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    func d(_ y: Int, _ m: Int, _ day: Int) -> Date { utc.date(from: DateComponents(year: y, month: m, day: day))! }

    @Test func removesInsertsAndDropsEmptyMonths() {
        let start = MonthIndex.build([("a", d(2024, 1, 5)), ("b", d(2024, 1, 9)), ("c", d(2024, 3, 1))], calendar: utc)
        let next = MonthIndex.apply(start, removed: ["c", "b"], inserted: [("x", d(2024, 1, 20)), ("y", d(2025, 6, 1))], calendar: utc)
        #expect(next.map(\.key) == [MonthKey(year: 2025, month: 6), MonthKey(year: 2024, month: 1)])
        #expect(next[1].assetIDs == ["a", "x"])
        #expect(next[0].assetIDs == ["y"])
    }

    @Test func matchesAFullRebuild() {
        let items = (0..<200).map { ("p\($0)", d(2020 + $0 % 5, 1 + $0 % 12, 1 + $0 % 27)) }
        let removed = Set((0..<200).filter { $0 % 7 == 0 }.map { "p\($0)" })
        let inserted = (0..<30).map { ("n\($0)", d(2023, 1 + $0 % 12, 3)) }
        let incremental = MonthIndex.apply(MonthIndex.build(items, calendar: utc), removed: removed, inserted: inserted, calendar: utc)
        let full = MonthIndex.build(items.filter { !removed.contains($0.0) } + inserted, calendar: utc)
        #expect(incremental.map(\.key) == full.map(\.key))
        #expect(incremental.map { Set($0.assetIDs) } == full.map { Set($0.assetIDs) })
    }

    @Test func noChangesIsIdentity() {
        let start = MonthIndex.build([("a", d(2024, 1, 5))], calendar: utc)
        #expect(MonthIndex.apply(start, removed: [], inserted: [], calendar: utc).map(\.assetIDs) == [["a"]])
    }
}

@Suite struct BytesFormatTests {
    @Test func zeroIsNumeric() {
        #expect(Bytes.format(0) == "0 KB" || Bytes.format(0) == "0 bytes")
        #expect(!Bytes.format(0).contains("Zero"))
    }
}
