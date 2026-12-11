import Foundation
import Testing
@testable import MemoriKit

@Suite struct BestPickerTests {
    func c(_ id: String, fav: Bool = false, px: Int = 100, bytes: Int64 = 1, dt: TimeInterval = 0) -> BestPicker.Candidate {
        .init(id: id, isFavorite: fav, pixels: px, bytes: bytes, date: Date(timeIntervalSince1970: dt))
    }

    @Test func favoriteWins() {
        #expect(BestPicker.best([c("a", px: 999), c("b", fav: true)]) == "b")
    }

    @Test func thenPixelsThenBytesThenNewest() {
        #expect(BestPicker.best([c("a", px: 100), c("b", px: 200)]) == "b")
        #expect(BestPicker.best([c("a", bytes: 5), c("b", bytes: 9)]) == "b")
        #expect(BestPicker.best([c("a", dt: 10), c("b", dt: 5)]) == "a")
    }
}

@Suite struct RelativeAgeTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    @Test func labels() {
        #expect(RelativeAge.label(for: now, now: now, calendar: cal) == "TODAY")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-86_400), now: now, calendar: cal) == "YESTERDAY")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-4 * 86_400), now: now, calendar: cal) == "4 DAYS AGO")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-20 * 86_400), now: now, calendar: cal) == "2 WEEKS AGO")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-70 * 86_400), now: now, calendar: cal) == "2 MONTHS AGO")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-800 * 86_400), now: now, calendar: cal) == "2 YEARS AGO")
        #expect(RelativeAge.label(for: now.addingTimeInterval(-400 * 86_400), now: now, calendar: cal) == "1 YEAR AGO")
    }
}

@Suite struct DuplicateAchievementTests {
    @Test func resolvingGroupsUnlocks() {
        var s = GameState()
        for _ in 0..<50 { GameEngine.resolveDuplicateGroup(&s) }
        #expect(s.duplicateGroupsResolved == 50)
        #expect(Achievements.newlyUnlocked(s, alreadyUnlocked: []).map(\.id).contains("duplicates.50"))
    }

    @Test func oldSavedStateWithoutNewFieldStillDecodes() throws {
        let json = #"{"xp":5,"comboCount":0,"bestCombo":0,"streakDays":0,"bestStreak":0,"todaySwipes":0,"totalSwipes":1,"totalKept":1,"totalMarkedForDelete":0,"totalDeleted":0,"bytesFreed":0,"screenshotsDeleted":0,"videoBytesToday":0,"maxVideoBytesInDay":0,"onThisDayDays":0,"clearedMonths":[],"clearedYears":[]}"#
        let s = try JSONDecoder().decode(GameState.self, from: Data(json.utf8))
        #expect(s.totalSwipes == 1)
        #expect(s.duplicateGroupsResolved == 0)
    }
}
