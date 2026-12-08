import Foundation
import Testing
@testable import MemoriKit

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func date(_ day: Int, _ seconds: TimeInterval = 0) -> Date {
    // 2026-01-<day> 12:00 UTC + seconds
    utc.date(from: DateComponents(year: 2026, month: 1, day: day, hour: 12))!.addingTimeInterval(seconds)
}

@Suite struct SwipeTests {
    @Test func swipeCountsKeepAndDelete() {
        var s = GameState()
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: nil, at: date(1), calendar: utc)
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: nil, at: date(1, 1), calendar: utc)
        #expect(s.totalSwipes == 2)
        #expect(s.totalKept == 1)
        #expect(s.totalMarkedForDelete == 1)
    }

    @Test func swipeRecordsVisitedYear() {
        var s = GameState()
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: 2015, at: date(1), calendar: utc)
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: 2015, at: date(1, 1), calendar: utc)
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: 2019, at: date(1, 2), calendar: utc)
        #expect(s.visitedYears == [2015, 2019])
        #expect(s.totalSwipes == 3)
    }

    @Test func nilPhotoYearRecordsNothing() {
        var s = GameState()
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: nil, at: date(1), calendar: utc)
        #expect(s.visitedYears.isEmpty)
    }

    @Test func undoKeepsVisitedYears() {
        var s = GameState()
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: 2015, at: date(1), calendar: utc)
        GameEngine.swipe(&s, .keep, mode: .month, photoYear: 2019, at: date(1, 1), calendar: utc)
        GameEngine.undo(&s, .keep)
        #expect(s.totalSwipes == 1)
        #expect(s.totalKept == 1)
        #expect(s.visitedYears == [2015, 2019])
    }

    @Test func undoOfDeleteDecrementsPendingCounter() {
        var s = GameState()
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: nil, at: date(1), calendar: utc)
        GameEngine.undo(&s, .delete)
        #expect(s.totalMarkedForDelete == 0)
        #expect(s.totalSwipes == 0)
    }
}

@Suite struct DeletionTests {
    @Test func confirmDeletionTracksTotals() {
        var s = GameState()
        GameEngine.confirmDeletion(&s, count: 3, bytes: 250_000_000, screenshots: 1, videoBytes: 0, at: date(1), calendar: utc)
        #expect(s.bytesFreed == 250_000_000)
        #expect(s.totalDeleted == 3)
        #expect(s.screenshotsDeleted == 1)
    }

    @Test func videoBytesTrackedPerDay() {
        var s = GameState()
        GameEngine.confirmDeletion(&s, count: 1, bytes: 600_000_000, screenshots: 0, videoBytes: 600_000_000, at: date(1), calendar: utc)
        GameEngine.confirmDeletion(&s, count: 1, bytes: 500_000_000, screenshots: 0, videoBytes: 500_000_000, at: date(1, 60), calendar: utc)
        #expect(s.maxVideoBytesInDay == 1_100_000_000)
        GameEngine.confirmDeletion(&s, count: 1, bytes: 100, screenshots: 0, videoBytes: 100, at: date(2), calendar: utc)
        #expect(s.maxVideoBytesInDay == 1_100_000_000)
    }

    @Test func pendingCounterDropsOnConfirm() {
        var s = GameState()
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: nil, at: date(1), calendar: utc)
        GameEngine.swipe(&s, .delete, mode: .month, photoYear: nil, at: date(1, 1), calendar: utc)
        GameEngine.confirmDeletion(&s, count: 2, bytes: 0, screenshots: 0, videoBytes: 0, at: date(1, 2), calendar: utc)
        #expect(s.totalMarkedForDelete == 0)
    }
}

@Suite struct ModeTrackingTests {
    @Test func onThisDayCountsDistinctDays() {
        var s = GameState()
        GameEngine.swipe(&s, .keep, mode: .onThisDay, photoYear: nil, at: date(1), calendar: utc)
        GameEngine.swipe(&s, .keep, mode: .onThisDay, photoYear: nil, at: date(1, 100), calendar: utc)
        GameEngine.swipe(&s, .keep, mode: .onThisDay, photoYear: nil, at: date(2), calendar: utc)
        GameEngine.swipe(&s, .keep, mode: .random, photoYear: nil, at: date(3), calendar: utc)
        #expect(s.onThisDayDays == 2)
    }

    @Test func clearedMonthsAndYearsAreDistinct() {
        var s = GameState()
        #expect(GameEngine.markMonthCleared(&s, MonthKey(year: 2024, month: 3)) == true)
        #expect(GameEngine.markMonthCleared(&s, MonthKey(year: 2024, month: 3)) == false)
        GameEngine.markYearCleared(&s, 2024)
        GameEngine.markYearCleared(&s, 2024)
        #expect(s.clearedMonths.count == 1)
        #expect(s.clearedYears == [2024])
    }

    @Test func stateRoundTripsThroughJSON() throws {
        var s = GameState()
        GameEngine.swipe(&s, .delete, mode: .screenshots, photoYear: nil, at: date(1), calendar: utc)
        GameEngine.markMonthCleared(&s, MonthKey(year: 2025, month: 12))
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(GameState.self, from: data) == s)
    }
}
