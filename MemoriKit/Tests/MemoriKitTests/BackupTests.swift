import Foundation
import Testing
@testable import MemoriKit

@Suite struct BackupTests {
    func snapshot() -> BackupSnapshot {
        var game = GameState()
        game.totalSwipes = 420
        game.visitedYears = [2015, 2019]
        game.bytesFreed = 5_000_000
        return BackupSnapshot(
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            game: game,
            unlocked: ["swipes.100": Date(timeIntervalSince1970: 1_790_000_000)],
            reviews: [
                .init(localID: "L1", cloudID: "C1", decision: .keep, date: Date(timeIntervalSince1970: 1), deletedAt: nil, bytes: 10, isScreenshot: false, isVideo: false),
                .init(localID: "L2", cloudID: nil, decision: .delete, date: Date(timeIntervalSince1970: 2), deletedAt: nil, bytes: 20, isScreenshot: true, isVideo: false),
                .init(localID: "L3", cloudID: "C3", decision: .delete, date: Date(timeIntervalSince1970: 3), deletedAt: Date(timeIntervalSince1970: 4), bytes: 30, isScreenshot: false, isVideo: true),
            ],
            bookmarks: [.init(localID: "L1", cloudID: "C1", date: Date(timeIntervalSince1970: 5))],
            history: [.init(localID: "L5", cloudID: "C5"), .init(localID: "L1", cloudID: "C1"), .init(localID: "L6", cloudID: nil)]
        )
    }

    @Test func historyRemapsToThisDeviceInOrder() {
        // New device: C5 → N5, C1 → N1; L6 has no cloud id and isn't here.
        let ids = BackupSnapshot.remap(snapshot().history ?? [], cloudToLocal: ["C5": "N5", "C1": "N1"], existingLocal: [])
        #expect(ids == ["N5", "N1"])
        let same = BackupSnapshot.remap(snapshot().history ?? [], cloudToLocal: [:], existingLocal: ["L6", "L1"])
        #expect(same == ["L1", "L6"])
    }

    @Test func backupWithoutHistoryStillDecodes() throws {
        var s = snapshot()
        s.history = nil
        var json = try JSONSerialization.jsonObject(with: BackupSnapshot.encode(s)) as! [String: Any]
        json.removeValue(forKey: "history")
        let old = try BackupSnapshot.decode(JSONSerialization.data(withJSONObject: json))
        #expect(old.history == nil)
        #expect(old.reviews.count == 3)
    }

    @Test func roundTripsThroughJSON() throws {
        let s = snapshot()
        let data = try BackupSnapshot.encode(s)
        #expect(try BackupSnapshot.decode(data) == s)
        #expect(s.version == BackupSnapshot.currentVersion)
    }

    @Test func remapPrefersCloudIDThenFallsBackToLocalID() {
        // New device: C1 now lives at N1; C3 is gone; L2 (no cloud id) still exists locally.
        let mapped = BackupSnapshot.remap(
            snapshot().reviews,
            cloudToLocal: ["C1": "N1"],
            existingLocal: ["L2"]
        )
        #expect(mapped.map(\.localID) == ["N1", "L2", "L3"])
    }

    @Test func deletedEntriesSurviveWithoutAMatch() {
        // Already-deleted photos have no asset anymore; keep them so stats history is intact.
        let mapped = BackupSnapshot.remap(snapshot().reviews, cloudToLocal: [:], existingLocal: [])
        #expect(mapped.map(\.localID) == ["L3"])
        #expect(mapped[0].deletedAt != nil)
    }

    @Test func pendingDeletesAreDroppedWhenAssetMissing() {
        let mapped = BackupSnapshot.remap(snapshot().reviews, cloudToLocal: ["C1": "N1"], existingLocal: [])
        #expect(!mapped.contains { $0.localID == "L2" })
    }

    @Test func autoBackupThrottle() {
        let now = Date(timeIntervalSince1970: 10_000)
        #expect(BackupSnapshot.isDue(last: nil, now: now))
        #expect(!BackupSnapshot.isDue(last: now.addingTimeInterval(-300), now: now))
        #expect(BackupSnapshot.isDue(last: now.addingTimeInterval(-601), now: now))
    }

    @Test func testLegacyGameKeysDecode() throws {
        let json = """
        {"version":1,"createdAt":"2026-01-01T00:00:00Z",
         "game":{"xp":1200,"comboCount":4,"bestStreak":9,"totalSwipes":340,"bytesFreed":2100000000},
         "unlocked":{},"reviews":[],"bookmarks":[]}
        """
        let snap = try BackupSnapshot.decode(Data(json.utf8))
        #expect(snap.game.totalSwipes == 340)
        #expect(snap.game.bytesFreed == 2_100_000_000)
        #expect(snap.game.visitedYears.isEmpty)
    }

    @Test func fileNames() {
        #expect(BackupSnapshot.fileName == "Memori-backup.json")
        #expect(BackupSnapshot.legacyFileNames == ["Nuke-backup.json"])
    }
}
