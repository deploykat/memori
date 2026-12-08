import XCTest

final class GalaxyTests: XCTestCase {
    private func openGalaxy(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES"] + extra
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()
        let row = app.buttons["settings.supporters"]
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        row.tap()
        return app
    }

    /// A supporter names a star (profanity is rejected inline), then finds it with the locate button.
    func testAddMyStarAndLocate() {
        let app = openGalaxy(["-debugSupporter", "YES", "-debugGalaxyMock", "YES"])
        let join = app.buttons["galaxy.join"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        attach(app, "galaxy-overview")
        join.tap()
        let field = app.textFields["galaxy.nameField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText("fuck")
        app.buttons["galaxy.nameAdd"].tap()
        XCTAssertTrue(app.staticTexts["galaxy.nameError"].waitForExistence(timeout: 2))
        field.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 1) { app.menuItems["Select All"].tap() }
        field.typeText("Nova")
        app.buttons["galaxy.nameAdd"].tap()

        let locate = app.buttons["galaxy.locate"]
        XCTAssertTrue(locate.waitForExistence(timeout: 3))
        XCTAssertTrue(locate.label.contains("Nova"), locate.label)
        sleep(3) // star arrives, camera flies to it
        attach(app, "galaxy-my-star")

        app.buttons["galaxy.overview"].tap()
        sleep(2)
        attach(app, "galaxy-back-to-overview")
        app.buttons["galaxy.close"].tap()
        XCTAssertTrue(app.buttons["settings.supporters"].waitForExistence(timeout: 3))
    }

    /// A free user sees the galaxy; "Add my star" opens the Supporter Pack instead of the name card.
    func testFreeUserAddOpensPack() {
        let app = openGalaxy(["-debugSupporter", "NO", "-debugGalaxyMock", "YES"])
        let join = app.buttons["galaxy.join"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        join.tap()
        XCTAssertFalse(app.textFields["galaxy.nameField"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["pack.buy"].waitForExistence(timeout: 3) || app.sheets.firstMatch.exists
                      || app.otherElements["pack.sheet"].exists || app.staticTexts["Supporter Pack"].exists)
    }

    /// Without CloudKit the galaxy still opens, and a supporter's saved star shows up as the locate button.
    func testFallbackKeepsLocalStar() {
        var app = openGalaxy(["-debugSupporter", "YES"])
        XCTAssertTrue(app.buttons["galaxy.join"].waitForExistence(timeout: 5))
        app.buttons["galaxy.join"].tap()
        app.textFields["galaxy.nameField"].typeText("Moon")
        app.buttons["galaxy.nameAdd"].tap()
        XCTAssertTrue(app.buttons["galaxy.locate"].waitForExistence(timeout: 3))
        sleep(1)
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let row = app.buttons["settings.supporters"]
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        row.tap()
        let locate = app.buttons["galaxy.locate"]
        XCTAssertTrue(locate.waitForExistence(timeout: 5))
        XCTAssertTrue(locate.label.contains("Moon"), locate.label)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
