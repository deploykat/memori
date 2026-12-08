import XCTest

final class SupporterTests: XCTestCase {
    private func launch(_ flag: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", flag]
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()
        return app
    }

    private func reveal(_ el: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<8 where !el.exists || !el.isHittable { app.swipeUp() }
    }

    /// The StoreKit purchase sheet can't be driven reliably by XCUITest, so this covers the debug-arg paths.
    func testBuyAndRestore() {
        var app = launch("NO")
        reveal(app.buttons["settings.buyPack"], app)
        XCTAssertTrue(app.buttons["settings.buyPack"].exists, "buy row shows when not a supporter")
        XCTAssertTrue(app.buttons["settings.restore"].exists, "restore button exists")
        XCTAssertFalse(app.staticTexts["settings.thanks"].exists)
        app.terminate()

        app = launch("YES")
        let thanks = app.descendants(matching: .any)["settings.thanks"]
        for _ in 0..<8 where !thanks.exists { app.swipeUp() }
        XCTAssertTrue(thanks.exists, "thanks shows when a supporter")
        XCTAssertFalse(app.buttons["settings.buyPack"].exists)
        XCTAssertTrue(app.buttons["settings.restore"].exists)
    }
}
