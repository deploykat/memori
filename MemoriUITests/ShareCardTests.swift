import XCTest

/// Press and hold the stats box, the Progress card and an unlocked achievement → story-sized share card.
final class ShareCardTests: XCTestCase {
    func testShareCardsFromStatsProgressAndAchievement() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))

        // Something to brag about: a like (unlocks "First Like") and a few keeps.
        app.buttons["mode.random"].tap()
        XCTAssertTrue(app.buttons["rail.favorite"].waitForExistence(timeout: 5))
        app.buttons["rail.favorite"].tap()
        for _ in 0..<3 { app.buttons["keepButton"].tap(); usleep(300_000) }
        sleep(3) // the first-like toast sits over the top bar for a moment
        app.buttons["deck.back"].tap()
        if !app.buttons["mode.random"].waitForExistence(timeout: 3) { app.buttons["deck.back"].tap() }

        // Home stats box
        let stats = app.staticTexts["stat.freed"]
        XCTAssertTrue(stats.waitForExistence(timeout: 5))
        sleep(1) // let the back navigation settle
        stats.press(forDuration: 1.2)
        let share = app.buttons["Share"]
        XCTAssertTrue(share.waitForExistence(timeout: 3), "holding the stats box should offer Share")
        attach(app, "stats-card")
        share.tap()
        sleep(3) // the share sheet runs in a system process, so its buttons aren't visible to the test
        attach(app, "share-sheet")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.49))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.0)))
        sleep(1)
        XCTAssertTrue(stats.isHittable, "share sheet should close")

        // Progress card
        app.tabBars.buttons["Progress"].tap()
        let percent = app.staticTexts["progress.percent"]
        XCTAssertTrue(percent.waitForExistence(timeout: 5))
        sleep(1)
        percent.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 3), "holding the progress card should offer Share")
        attach(app, "progress-card")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap() // empty space below the menu
        sleep(1)

        // Unlocked achievement
        let like = app.staticTexts["First Like"]
        for _ in 0..<6 where !like.isHittable { app.swipeUp() }
        like.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 3), "holding an unlocked achievement should offer Share")
        attach(app, "achievement-card")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
