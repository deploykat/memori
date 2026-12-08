import XCTest

/// Home → Categories: collapsed by default to the first four tiles (Recents, On This Day, Duplicates, Random),
/// opens with the header, and stays the way it was left.
final class HomeCategoriesTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.introDone + ["-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        return app
    }

    func testCollapsedByDefaultAndRemembered() {
        var app = launch()
        let toggle = app.buttons["home.categories.toggle"]
        if toggle.value as? String == "open" { toggle.tap() } // a previous run left it open
        XCTAssertEqual(toggle.value as? String, "closed")
        XCTAssertTrue(app.buttons["mode.recents"].exists)
        XCTAssertTrue(app.buttons["mode.random"].exists)
        XCTAssertFalse(app.buttons["mode.screenshots"].exists, "collapsed shows only the first four")
        XCTAssertFalse(app.buttons["mode.trash"].exists)

        toggle.tap()
        XCTAssertTrue(app.buttons["mode.screenshots"].waitForExistence(timeout: 3))
        app.terminate()

        app = launch()
        XCTAssertEqual(app.buttons["home.categories.toggle"].value as? String, "open", "open state is remembered")
        app.buttons["home.categories.toggle"].tap() // leave it collapsed, the default
        XCTAssertFalse(app.buttons["mode.screenshots"].waitForExistence(timeout: 2))
    }
}
