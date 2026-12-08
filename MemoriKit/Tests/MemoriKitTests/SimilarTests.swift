import Foundation
import Testing
@testable import MemoriKit

@Suite struct SimilarGrouperTests {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func items(_ times: [TimeInterval]) -> [DuplicateGrouper.Item] {
        times.enumerated().map { .init(id: "p\($0.offset)", date: t0.addingTimeInterval($0.element), pixelWidth: 4000, pixelHeight: 3000) }
    }

    @Test func closeShotsWithinWindowGroup() {
        let list = items([0, 60, 200, 2000])
        let groups = SimilarGrouper.group(list) { _, _ in 0.4 }
        #expect(groups == [["p0", "p1", "p2"]])
    }

    @Test func gapLongerThanWindowSplits() {
        let list = items([0, 10, 10 + SimilarGrouper.window + 1, 10 + SimilarGrouper.window + 5])
        #expect(SimilarGrouper.group(list) { _, _ in 0.1 } == [["p0", "p1"], ["p2", "p3"]])
    }

    @Test func distanceAtThresholdIsNotSimilar() {
        #expect(SimilarGrouper.group(items([0, 1])) { _, _ in SimilarGrouper.threshold }.isEmpty)
    }

    @Test func missingPrintNeverJoins() {
        #expect(SimilarGrouper.group(items([0, 1])) { _, _ in nil }.isEmpty)
    }

    @Test func driftAwayFromFirstPhotoStartsNewGroup() {
        // Each photo looks like the previous one, but p2 no longer looks like p0: no chaining.
        let list = items([0, 10, 20, 30])
        let groups = SimilarGrouper.group(list) { i, j in abs(i - j) == 1 ? 0.3 : 0.9 }
        #expect(groups == [["p0", "p1"], ["p2", "p3"]])
    }

    @Test func groupsAreCappedAtMaxSize() {
        let list = items((0..<(SimilarGrouper.maxSize + 3)).map { TimeInterval($0) })
        let groups = SimilarGrouper.group(list) { _, _ in 0.1 }
        #expect(groups.map(\.count) == [SimilarGrouper.maxSize, 3])
    }

    @Test func groupInsideADuplicateGroupIsCovered() {
        #expect(SimilarGrouper.isCovered(["a", "b"], byDuplicates: [["a", "b", "c"]]))
        #expect(!SimilarGrouper.isCovered(["a", "b", "d"], byDuplicates: [["a", "b", "c"]]))
        #expect(!SimilarGrouper.isCovered(["a", "d"], byDuplicates: [["a", "b"], ["d", "e"]]))
    }

    @Test func foldInsertsNewGroup() {
        #expect(SimilarGrouper.fold(["a", "b"], into: [["x", "y"]]) == .insert(["a", "b"]))
    }

    @Test func foldExtendsOverlappingGroup() {
        #expect(SimilarGrouper.fold(["b", "c"], into: [["x", "y"], ["a", "b"]]) == .extend(1, ["a", "b", "c"]))
    }

    @Test func foldSkipsKnownGroup() {
        #expect(SimilarGrouper.fold(["a", "b"], into: [["a", "b", "c"]]) == .skip)
    }

    @Test func foldPastMaxSizeKeepsOnlyNewPhotos() {
        let full = Set((0..<SimilarGrouper.maxSize).map { "e\($0)" })
        #expect(SimilarGrouper.fold(["e0", "n1", "n2"], into: [full]) == .insert(["n1", "n2"]))
        #expect(SimilarGrouper.fold(["e0", "n1"], into: [full]) == .skip)
    }
}

@Suite struct ReviewPromptTests {
    @Test func asksAfterBigCleanup() {
        #expect(ReviewPrompt.shouldAsk(bytesFreed: 150_000_000, deleted: 5, isBeta: false, lastAskedVersion: nil, currentVersion: "2.0"))
        #expect(ReviewPrompt.shouldAsk(bytesFreed: 1_000, deleted: 40, isBeta: false, lastAskedVersion: "1.9", currentVersion: "2.0"))
    }

    @Test func neverOnTestFlight() {
        #expect(!ReviewPrompt.shouldAsk(bytesFreed: 500_000_000, deleted: 100, isBeta: true, lastAskedVersion: nil, currentVersion: "2.0"))
    }

    @Test func oncePerVersion() {
        #expect(!ReviewPrompt.shouldAsk(bytesFreed: 500_000_000, deleted: 100, isBeta: false, lastAskedVersion: "2.0", currentVersion: "2.0"))
    }

    @Test func smallOrKeepOnlyDecksDontAsk() {
        #expect(!ReviewPrompt.shouldAsk(bytesFreed: 10_000_000, deleted: 3, isBeta: false, lastAskedVersion: nil, currentVersion: "2.0"))
        #expect(!ReviewPrompt.shouldAsk(bytesFreed: 0, deleted: 0, isBeta: false, lastAskedVersion: nil, currentVersion: "2.0"))
    }
}
