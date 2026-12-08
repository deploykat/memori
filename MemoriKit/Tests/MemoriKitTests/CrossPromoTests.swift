import Foundation
import Testing
@testable import MemoriKit

struct CrossPromoTests {
    @Test func routes() {
        #expect(CrossPromo.route(for: URL(string: "memori://")!) == .home)
        #expect(CrossPromo.route(for: URL(string: "memori://galaxy")!) == .galaxy)
        #expect(CrossPromo.route(for: URL(string: "MEMORI://Galaxy")!) == .galaxy)
        #expect(CrossPromo.route(for: URL(string: "memori:///galaxy")!) == .galaxy)
        #expect(CrossPromo.route(for: URL(string: "memori://settings")!) == .home)
        #expect(CrossPromo.route(for: URL(string: "undyingstar://galaxy")!) == nil)
    }
}
