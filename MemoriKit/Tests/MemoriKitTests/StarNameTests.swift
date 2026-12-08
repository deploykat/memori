import Testing
@testable import MemoriKit

struct StarNameTests {
    @Test func trims() { #expect(StarName.validate("  Nova \n") == .ok("Nova")) }
    @Test func emptyIsAnonymous() {
        #expect(StarName.validate("") == .ok("Anonymous"))
        #expect(StarName.validate("   ") == .ok("Anonymous"))
    }
    @Test func capsAt24() {
        let r = StarName.validate(String(repeating: "a", count: 40))
        #expect(r == .ok(String(repeating: "a", count: 24)))
    }
    @Test func rejectsEnglishCaseAndSpaceInsensitive() {
        #expect(StarName.validate("FuCk") == .rejected)
        #expect(StarName.validate("s h i t") == .rejected)
        #expect(StarName.validate("b.i.t.c.h") == .rejected)
        #expect(StarName.validate("sh1t") == .rejected)
    }
    @Test func rejectsThai() {
        #expect(StarName.validate("ไอ้ควย") == .rejected)
        #expect(StarName.validate("เห ี้ย") == .rejected)
        #expect(StarName.validate("แม่ง") == .rejected)
    }
    @Test func acceptsOrdinaryNames() {
        #expect(StarName.validate("Dickson") == .ok("Dickson"))
        #expect(StarName.validate("มินท์") == .ok("มินท์"))
        #expect(StarName.validate("Mochi & Neko") == .ok("Mochi & Neko"))
    }
    @Test func remoteNamesAreCleaned() {
        #expect(StarName.display(nil) == "Anonymous")
        #expect(StarName.display("fuck you") == "Anonymous")
        #expect(StarName.display("Mo\u{202E}chi\u{200B}") == "Mochi")
        #expect(StarName.display("\u{0007}  ") == "Anonymous")
        #expect(StarName.display(String(repeating: "a", count: 300)).count == 24)
        #expect(StarName.display("มินท์") == "มินท์")
    }
}
