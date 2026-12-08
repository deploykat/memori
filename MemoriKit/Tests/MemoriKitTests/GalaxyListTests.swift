import Foundation
import Testing
@testable import MemoriKit

struct GalaxyListTests {
    /// Proofs in these tests are stand-ins: "ok:<id>" is a valid purchase, anything else is not.
    static func id(_ proof: String) -> String? { proof.hasPrefix("ok:") ? String(proof.dropFirst(3)) : nil }
    func rec(_ n: String, _ proof: String?, _ name: String? = "Mochi") -> GalaxyRecord {
        GalaxyRecord(recordName: n, name: name, proof: proof)
    }

    @Test func onlyPurchasedStarsShowAndNumbersSkipFakes() {
        let stars = GalaxyList.visible([rec("a", "ok:1"), rec("spam", nil), rec("b", "bad"), rec("c", "ok:2")],
                                       mine: nil, hidden: [], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["a", "c"])
        #expect(stars.map(\.index) == [0, 1])
    }

    @Test func copiedProofKeepsOnlyTheFirst() {
        let stars = GalaxyList.visible([rec("a", "ok:1"), rec("copy", "ok:1")], mine: nil, hidden: [], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["a"])
    }

    @Test func proofPastedIntoAnOlderRecordDoesNotCount() {
        let thief = GalaxyRecord(recordName: "thief", name: "x", proof: "ok:1", edited: true)
        let stars = GalaxyList.visible([thief, rec("real", "ok:1")], mine: nil, hidden: [], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["real"])
    }

    @Test func myStarAlwaysShows() {
        let stars = GalaxyList.visible([rec("a", "ok:1"), rec("me", nil)], mine: "me", hidden: ["me"], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["a", "me"])
        #expect(stars.last?.isMe == true)
    }

    @Test func reportedStarsKeepTheirNumber() {
        let stars = GalaxyList.visible([rec("a", "ok:1"), rec("b", "ok:2"), rec("c", "ok:3")],
                                       mine: nil, hidden: ["b"], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["a", "c"])
        #expect(stars.map(\.index) == [0, 2])
    }

    @Test func namesAreCleaned() {
        let stars = GalaxyList.visible([rec("a", "ok:1", "fuck"), rec("b", "ok:2", nil)], mine: nil, hidden: [],
                                       purchaseID: Self.id)
        #expect(stars.map(\.name) == ["Anonymous", "Anonymous"])
    }

    @Test func bannedStarHidesWithItsCopies() {
        let stars = GalaxyList.visible([rec("banned", "ok:1"), rec("copy", "ok:1"), rec("b", "ok:2")], mine: nil,
                                       hidden: [], banned: ["banned"], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["b"])
        #expect(stars.map(\.index) == [0])
    }

    /// The old way of hiding (setting `hidden` on the record) edits it, so it no longer counts either.
    @Test func editedRecordNeverCounts() {
        let flagged = GalaxyRecord(recordName: "flagged", name: "x", proof: "ok:1", edited: true)
        let stars = GalaxyList.visible([flagged, rec("b", "ok:2")], mine: nil, hidden: [], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["b"])
    }

    @Test func myBannedStarStillShowsToMe() {
        let stars = GalaxyList.visible([rec("me", "ok:1")], mine: "me", hidden: [], banned: ["me"], purchaseID: Self.id)
        #expect(stars.map(\.recordName) == ["me"])
    }

    /// Hidden the old way (`hidden` = 1 edits the record), then banned: copies of its proof stay hidden.
    @Test func bannedLegacyHideKeepsItsPurchase() {
        let legacy = GalaxyRecord(recordName: "legacy", name: "x", proof: "ok:1", edited: true)
        let stars = GalaxyList.visible([legacy, rec("copy", "ok:1")], mine: nil, hidden: [], banned: ["legacy"],
                                       purchaseID: Self.id)
        #expect(stars.isEmpty)
    }
}
