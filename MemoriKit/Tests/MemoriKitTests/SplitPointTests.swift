import Testing
@testable import MemoriKit

@Suite struct SplitPointTests {
    @Test func clampKeepsHalfSecondEachSide() {
        #expect(SplitPoint.clamp(0, duration: 10) == 0.5)
        #expect(SplitPoint.clamp(9.9, duration: 10) == 9.5)
        #expect(SplitPoint.clamp(4, duration: 10) == 4)
    }

    @Test func tooShortToSplitHasNoCut() {
        #expect(SplitPoint.canSplit(duration: 0.9) == false)
        #expect(SplitPoint.canSplit(duration: 1.0) == true)
    }

    @Test func rangesCoverWholeVideo() {
        let r = SplitPoint.ranges(cut: 3, duration: 10)
        #expect(r == [0...3, 3...10])
    }

    @Test func rangesClampTheCut() {
        #expect(SplitPoint.ranges(cut: 0, duration: 10) == [0...0.5, 0.5...10])
    }
}
