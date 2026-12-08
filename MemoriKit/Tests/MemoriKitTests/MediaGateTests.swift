import Testing
@testable import MemoriKit

struct MediaGateTests {
    @Test func freeUsersAlwaysGetPhotos() {
        for stored in MediaGate.allCases {
            #expect(effectiveFilter(stored: stored, isSupporter: false) == .photos)
        }
    }

    @Test func supportersKeepTheirChoice() {
        for stored in MediaGate.allCases {
            #expect(effectiveFilter(stored: stored, isSupporter: true) == stored)
        }
    }
}
