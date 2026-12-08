import Foundation
import Testing
@testable import MemoriKit

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite struct OnboardingTests {
    @Test func testPicksAmongNonEmpty() {
        let a = MonthKey(year: 2024, month: 3)
        let b = MonthKey(year: 2023, month: 7)
        let empty = MonthKey(year: 2022, month: 1)
        var rng = SplitMix64(seed: 42)
        var seen = Set<String>()
        for _ in 0..<200 {
            let c = FirstMemory.pick(onThisDayCount: 4, months: [(a, 10), (empty, 0), (b, 2)], using: &rng)
            switch c {
            case .onThisDay: seen.insert("otd")
            case .month(let k):
                #expect(k == a || k == b)
                seen.insert("\(k.year)-\(k.month)")
            case .random: Issue.record("unexpected random")
            }
        }
        #expect(seen.count == 3)
    }

    @Test func testOnThisDayExcludedWhenZero() {
        let a = MonthKey(year: 2024, month: 3)
        var rng = SplitMix64(seed: 1)
        for _ in 0..<50 {
            #expect(FirstMemory.pick(onThisDayCount: 0, months: [(a, 1)], using: &rng) == .month(a))
        }
    }

    @Test func testFallsBackToRandom() {
        var rng = SplitMix64(seed: 7)
        #expect(FirstMemory.pick(onThisDayCount: 0, months: [], using: &rng) == .random)
    }

    @Test func testTipOrder() {
        #expect(Tips.next(after: .swiped(total: 1), seen: []) == .swipeDownAlbum)
        #expect(Tips.next(after: .swiped(total: 3), seen: []) == .share)
        #expect(Tips.next(after: .deleted, seen: []) == .trashSafe)
        #expect(Tips.next(after: .deckEnded, seen: []) == .homeCategories)
        #expect(Tips.next(after: .swiped(total: 2), seen: []) == nil)
        #expect(Tips.next(after: .swiped(total: 4), seen: []) == nil)
    }

    @Test func testSeenTipsNeverRepeat() {
        #expect(Tips.next(after: .swiped(total: 1), seen: [.swipeDownAlbum]) == nil)
        #expect(Tips.next(after: .swiped(total: 3), seen: [.share]) == nil)
        #expect(Tips.next(after: .deleted, seen: [.trashSafe]) == nil)
        #expect(Tips.next(after: .deckEnded, seen: [.homeCategories]) == nil)
        #expect(Tips.next(after: .deleted, seen: [.share]) == .trashSafe)
    }
    @Test func focusTipOnlyForSupportersOnce() {
        #expect(Tips.next(after: .deckOpened(supporter: false), seen: []) == nil)
        #expect(Tips.next(after: .deckOpened(supporter: true), seen: []) == .focus)
        #expect(Tips.next(after: .deckOpened(supporter: true), seen: [.focus]) == nil)
    }
}
