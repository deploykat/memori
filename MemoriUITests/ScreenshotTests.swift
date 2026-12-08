import XCTest

/// App Store screenshots. Only runs when asked: scripts/screenshots.sh (sets MEMORI_SCREENSHOTS=1).
final class ScreenshotTests: XCTestCase {
    func testAppStoreScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MEMORI_SCREENSHOTS"] == "1", "screenshots only")
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES", "-debugResetData", "YES", "-showFileSizes", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))

        // A little history so Home and Progress have something to show.
        app.buttons["mode.random"].tap()
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        for _ in 0..<12 { keep.tap(); usleep(250_000) }
        sleep(2)
        shot(app, "2-deck")
        app.buttons["deck.back"].tap()
        if !app.buttons["mode.random"].waitForExistence(timeout: 3) { app.buttons["deck.back"].tap() }

        // Let the analysis finish so category rings are gone.
        let noPeople = app.buttons["mode.noPeople"]
        let deadline = Date().addingTimeInterval(240)
        while (noPeople.value as? String) != "ready", Date() < deadline { sleep(2) }
        shot(app, "1-home")

        app.buttons["mode.duplicates"].tap()
        sleep(3)
        shot(app, "3-duplicates")
        app.navigationBars.buttons.firstMatch.tap()

        app.tabBars.buttons["Magic"].tap()
        sleep(2)
        shot(app, "4-lab")

        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["progress.percent"].waitForExistence(timeout: 30))
        sleep(3)
        shot(app, "5-progress")

        app.staticTexts["progress.percent"].press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "6-share")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
