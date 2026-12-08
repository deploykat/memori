import Foundation
import Testing
@testable import MemoriKit

@Suite struct AlbumLogTests {
    @Test func testRecordAndCount() {
        var log = AlbumLog()
        log.record(asset: "a1", album: "X")
        log.record(asset: "a2", album: "X")
        log.record(asset: "a3", album: "Y")
        #expect(log.albumsFilled == 2)
    }

    @Test func testUndoReturnsAlbum() {
        var log = AlbumLog()
        log.record(asset: "a1", album: "X")
        #expect(log.remove(asset: "a1") == "X")
        #expect(log.remove(asset: "a1") == nil)
    }

    @Test func testRecordOverwritesAlbum() {
        var log = AlbumLog()
        log.record(asset: "a1", album: "X")
        log.record(asset: "a1", album: "Y")
        #expect(log.entries["a1"] == "Y")
        #expect(log.albumsFilled == 1)
    }

    @Test func testRecentDedupeAndCap() {
        var list: [String] = []
        for id in ["A", "B", "C", "D", "E", "F"] {
            list = RecentAlbums.push(id, into: list)
        }
        #expect(RecentAlbums.limit == 5)
        #expect(RecentAlbums.push("C", into: list) == ["C", "F", "E", "D", "B"])
    }

    @Test func testCodableRoundTrip() throws {
        var log = AlbumLog()
        log.record(asset: "a1", album: "X")
        log.record(asset: "a2", album: "Y")
        let data = try JSONEncoder().encode(log)
        let decoded = try JSONDecoder().decode(AlbumLog.self, from: data)
        #expect(decoded == log)
    }
}
