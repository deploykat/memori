import XCTest

/// Supporters tap the photo to hide everything else (Focus), and tap again to come back. A tip shows on deck open.
final class FocusModeTests: XCTestCase {
    private func openDeck(supporter: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro
            + ["-debugSupporter", supporter ? "YES" : "NO", "-debugNoScan", "YES", "-memori.tips.seen", ""]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        app.buttons["mode.random"].tap()
        XCTAssertTrue(app.buttons["deck.back"].waitForExistence(timeout: 8))
        return app
    }

    func testSupporterTapsIntoFocusAndBack() {
        let app = openDeck(supporter: true)
        XCTAssertTrue(app.descendants(matching: .any)["coach.focus"].waitForExistence(timeout: 5), "focus tip on deck open")
        let card = app.descendants(matching: .any)["card.top"]
        card.tap()
        XCTAssertTrue(app.staticTexts["focus.hint"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["deck.back"].exists, "the bars hide in Focus")
        XCTAssertFalse(app.descendants(matching: .any)["coach.focus"].exists, "using Focus clears its tip")
        attach(app, "focus-on")
        card.tap()
        XCTAssertTrue(app.buttons["deck.back"].waitForExistence(timeout: 3))
        attach(app, "focus-off")
    }

    func testFreeUserTapDoesNothing() {
        let app = openDeck(supporter: false)
        XCTAssertFalse(app.descendants(matching: .any)["coach.focus"].waitForExistence(timeout: 2))
        app.descendants(matching: .any)["card.top"].tap()
        XCTAssertFalse(app.staticTexts["focus.hint"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["deck.back"].exists)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
