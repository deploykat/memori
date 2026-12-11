import Foundation
import Testing
@testable import MemoriKit

@Suite struct SeenHistoryTests {
    @Test func newestFirst() {
        var h = SeenHistory()
        h.push("a"); h.push("b"); h.push("c")
        #expect(h.ids == ["c", "b", "a"])
    }

    @Test func seeingAgainMovesToFront() {
        var h = SeenHistory()
        h.push("a"); h.push("b"); h.push("a")
        #expect(h.ids == ["a", "b"])
    }

    @Test func capDropsOldest() {
        var h = SeenHistory()
        for i in 0..<(SeenHistory.limit + 20) { h.push("p\(i)") }
        #expect(h.ids.count == SeenHistory.limit)
        #expect(h.ids.first == "p\(SeenHistory.limit + 19)")
        #expect(!h.ids.contains("p19"))
        #expect(h.ids.contains("p20"))
    }

    @Test func seedDedupesAndCaps() {
        let h = SeenHistory(ids: ["a", "b", "a"] + (0..<600).map { "x\($0)" })
        #expect(h.ids.prefix(3) == ["a", "b", "x0"])
        #expect(h.ids.count == SeenHistory.limit)
    }

    @Test func splitKeepsOrderAndPutsUnswipedWithKeep() {
        var h = SeenHistory()
        for id in ["kept", "gone", "seenOnly", "gone2"] { h.push(id) }
        let parts = h.split(deleted: ["gone", "gone2"])
        #expect(parts.keep == ["seenOnly", "kept"])
        #expect(parts.delete == ["gone2", "gone"])
    }

    @Test func clearEmpties() {
        var h = SeenHistory()
        h.push("a")
        h.clear()
        #expect(h.ids.isEmpty)
    }

    @Test func codableRoundTrip() throws {
        var h = SeenHistory()
        h.push("a"); h.push("b")
        let back = try JSONDecoder().decode(SeenHistory.self, from: JSONEncoder().encode(h))
        #expect(back == h)
    }
}
