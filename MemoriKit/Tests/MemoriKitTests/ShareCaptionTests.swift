import Foundation
import Testing
@testable import MemoriKit

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 12))!
private let taken = utc.date(from: DateComponents(year: 2023, month: 3, day: 14, hour: 9))!

@Suite struct ShareCaptionTests {
    private func text(_ d: ShareCaption.Detail, _ date: Date?, _ place: String? = nil) -> String {
        ShareCaption.text(detail: d, date: date, place: place, now: now, calendar: utc)
    }

    @Test func howLongAgo() {
        #expect(text(.howLongAgo, taken) == "Shared from Memori · 3 years ago")
        #expect(text(.howLongAgo, now) == "Shared from Memori · today")
    }

    @Test func date() {
        #expect(text(.date, taken) == "Shared from Memori · March 2023")
    }

    @Test func place() {
        #expect(text(.place, taken, "Chiang Mai") == "Shared from Memori · Chiang Mai")
    }

    @Test func placeFallsBackToDate() {
        #expect(text(.place, taken, nil) == "Shared from Memori · March 2023")
        #expect(text(.place, taken, "  ") == "Shared from Memori · March 2023")
        #expect(text(.place, nil, nil) == "Shared from Memori")
    }

    @Test func nothing() {
        #expect(text(.nothing, taken, "Chiang Mai") == "Shared from Memori")
    }

    @Test func noDateFallsBackToBase() {
        #expect(text(.howLongAgo, nil) == "Shared from Memori")
        #expect(text(.date, nil) == "Shared from Memori")
    }

    @Test func detailRawValuesAreStable() {
        // Stored in UserDefaults ("share.captionDetail").
        #expect(ShareCaption.Detail.allCases.map(\.rawValue) == ["howLongAgo", "date", "place", "nothing"])
        #expect(ShareCaption.Detail.allCases.map(\.title) == ["How long ago", "Date", "Place", "Nothing"])
    }
}

@Suite struct SharedCounterTests {
    @Test func legacyStateDecodesWithZeroShared() throws {
        let json = #"{"totalSwipes":5,"visitedYears":[2019]}"#
        let s = try JSONDecoder().decode(GameState.self, from: Data(json.utf8))
        #expect(s.totalShared == 0)
        #expect(s.totalSwipes == 5)
    }

    @Test func recordSharedIncrementsAndRoundTrips() throws {
        var s = GameState()
        GameEngine.recordShared(&s)
        GameEngine.recordShared(&s)
        #expect(s.totalShared == 2)
        let back = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(s))
        #expect(back.totalShared == 2)
    }
}
