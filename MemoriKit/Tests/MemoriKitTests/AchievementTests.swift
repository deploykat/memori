import Foundation
import Testing
@testable import MemoriKit

@Suite struct AchievementTests {
    @Test func catalogHasUniqueIdsAndAboutTwenty() {
        let ids = Achievements.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.count >= 20)
    }

    @Test func freshStateUnlocksNothing() {
        #expect(Achievements.newlyUnlocked(GameState(), alreadyUnlocked: []).isEmpty)
    }

    @Test func swipeCountUnlocksAndIsNotRepeated() {
        var s = GameState()
        s.totalSwipes = 100
        let first = Achievements.newlyUnlocked(s, alreadyUnlocked: [])
        #expect(first.map(\.id) == ["swipes.100"])
        #expect(Achievements.newlyUnlocked(s, alreadyUnlocked: ["swipes.100"]).isEmpty)
    }

    @Test func eachMetricUnlocks() {
        let cases: [(String, (inout GameState) -> Void)] = [
            ("bytes.1g", { $0.bytesFreed = 1_000_000_000 }),
            ("years.visited.5", { $0.visitedYears = [2010, 2011, 2012, 2013, 2014] }),
            ("months.1", { $0.clearedMonths = [MonthKey(year: 2024, month: 1)] }),
            ("years.1", { $0.clearedYears = [2024] }),
            ("screenshots.500", { $0.screenshotsDeleted = 500 }),
            ("video.1g.day", { $0.maxVideoBytesInDay = 1_000_000_000 }),
            ("onthisday.7", { $0.onThisDayDays = 7 }),
        ]
        for (id, mutate) in cases {
            var s = GameState()
            mutate(&s)
            #expect(Achievements.newlyUnlocked(s, alreadyUnlocked: []).map(\.id).contains(id), "\(id)")
        }
    }

    @Test func testRemovedIDsFiltered() {
        let d = Date(timeIntervalSince1970: 1)
        let out = Achievements.filterUnlocked(["combo.10": d, "streak.7": d, "level.10": d, "swipes.100": d])
        #expect(out == ["swipes.100": d])
        #expect(Achievements.removedIDs.count == 8)
        #expect(Achievements.all.allSatisfy { !Achievements.removedIDs.contains($0.id) })
    }

    @Test func testYearsVisitedMilestone() {
        var s = GameState()
        s.visitedYears = [2010, 2011, 2012, 2013]
        #expect(!Achievements.all.first { $0.id == "years.visited.5" }!.isMet(s))
        s.visitedYears.insert(2014)
        #expect(Achievements.all.first { $0.id == "years.visited.5" }!.isMet(s))
        #expect(!Achievements.all.first { $0.id == "years.visited.10" }!.isMet(s))
    }

    @Test func progressIsClamped() {
        var s = GameState()
        let a = Achievements.all.first { $0.id == "swipes.1000" }!
        s.totalSwipes = 250
        #expect(a.progress(s) == 0.25)
        s.totalSwipes = 5000
        #expect(a.progress(s) == 1)
    }
}

@Suite struct DeckQueueTests {
    let ids = (0..<10).map { "a\($0)" }

    @Test func sequentialSkipsReviewed() {
        var q = DeckQueue(count: ids.count)
        let reviewed: Set = ["a0", "a2", "a3"]
        let batch = q.next(3, id: { ids[$0] }, skip: reviewed.contains)
        #expect(batch.map(\.id) == ["a1", "a4", "a5"])
        #expect(batch.map(\.index) == [1, 4, 5])
        let rest = q.next(100, id: { ids[$0] }, skip: reviewed.contains)
        #expect(rest.map(\.id) == ["a6", "a7", "a8", "a9"])
        #expect(q.isExhausted)
    }

    @Test func shuffledVisitsEveryIndexOnce() {
        var rng = SeededGenerator(seed: 42)
        var q = DeckQueue.shuffled(count: ids.count, using: &rng)
        let all = q.next(100, id: { ids[$0] }, skip: { _ in false })
        #expect(Set(all.map(\.id)) == Set(ids))
        #expect(all.count == 10)
        #expect(all.map(\.id) != ids)
    }

    @Test func customOrder() {
        var q = DeckQueue(order: [9, 0, 5])
        #expect(q.next(5, id: { ids[$0] }, skip: { _ in false }).map(\.id) == ["a9", "a0", "a5"])
    }
}

@Suite struct MonthIndexTests {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: day))!
    }

    @Test func groupsNewestFirstAndCountsReviewed() {
        let items = [("x1", d(2024, 1, 5)), ("x2", d(2024, 3, 1)), ("x3", d(2024, 1, 20)), ("x4", d(2023, 12, 31))]
        let buckets = MonthIndex.build(items, calendar: utc)
        #expect(buckets.map(\.key) == [
            MonthKey(year: 2024, month: 3), MonthKey(year: 2024, month: 1), MonthKey(year: 2023, month: 12),
        ])
        #expect(buckets[1].assetIDs == ["x1", "x3"])
        #expect(buckets[1].reviewedCount(in: ["x3", "x2"]) == 1)
        #expect(buckets[1].isCleared(in: ["x1", "x3"]))
    }

    @Test func yearIsClearedOnlyWhenAllItsMonthsAre() {
        let items = [("a", d(2024, 1, 1)), ("b", d(2024, 2, 1)), ("c", d(2023, 5, 1))]
        let buckets = MonthIndex.build(items, calendar: utc)
        #expect(!MonthIndex.isYearCleared(2024, buckets: buckets, reviewed: ["a"]))
        #expect(MonthIndex.isYearCleared(2024, buckets: buckets, reviewed: ["a", "b"]))
    }
}

@Suite struct FormattingTests {
    @Test func bytes() {
        #expect(Bytes.format(1_500_000_000).contains("GB"))
        #expect(Bytes.format(2_000_000).contains("MB"))
    }
}

/// Deterministic RNG for tests.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct BytesPartsTests {
    @Test func splitsNumberAndUnit() {
        let p = Bytes.parts(758_800_000)
        #expect(p.unit == "MB")
        #expect(p.number.hasPrefix("758"))
        #expect(Bytes.parts(2_500_000_000).unit == "GB")
    }

    @Test func zeroIsNumeric() {
        let p = Bytes.parts(0)
        #expect(p.number == "0")
        #expect(!p.unit.isEmpty)
    }
}

@Suite struct FlipTests {
    @Test func flippingDeleteToKeepAndBack() {
        var s = GameState()
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: nil, at: .now)
        GameEngine.flip(&s, from: .delete)
        #expect(s.totalMarkedForDelete == 0)
        #expect(s.totalKept == 1)
        GameEngine.flip(&s, from: .keep)
        #expect(s.totalMarkedForDelete == 1)
        #expect(s.totalKept == 0)
    }
}

@Suite struct SocialAchievementTests {
    @Test func firstLike() {
        var s = GameState()
        GameEngine.recordLike(&s)
        let ids = Achievements.newlyUnlocked(s, alreadyUnlocked: []).map(\.id)
        #expect(ids.contains("like.first"))
        #expect(s.totalLikes == 1)
    }

    @Test func spaceTiersReachOneTerabyte() {
        let targets = Achievements.all.filter { $0.metric == .bytesFreed }.map(\.target)
        let GB: Int64 = 1_000_000_000
        for t in [10 * GB, 100 * GB, 1_000 * GB] { #expect(targets.contains(t)) }
        #expect(targets.max() == 1_000 * GB)
        #expect(targets == targets.sorted())
    }
}
