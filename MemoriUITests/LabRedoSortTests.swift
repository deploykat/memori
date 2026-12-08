import XCTest

final class LabRedoSortTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES", "-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        return app
    }

    func testLabVideosOnly() {
        let app = launch()
        app.tabBars.buttons["Magic"].tap()
        app.buttons["Videos"].tap()
        let start = app.buttons["lab.start"]
        // At least the two seeded videos (earlier tests may have added edited copies).
        func count() -> Int { Int(start.label.components(separatedBy: " ").dropFirst().first ?? "") ?? 0 }
        let deadline = Date().addingTimeInterval(15)
        while count() < 2, Date() < deadline { usleep(300_000) }
        XCTAssertGreaterThanOrEqual(count(), 2, start.label)
        attach(app, "lab")
        start.tap()
        XCTAssertTrue(app.buttons["rail.mute"].waitForExistence(timeout: 8), "Expert videos deck should show a video")
    }

    func testSortToggleAndRedo() {
        let app = launch()
        app.buttons["mode.recents"].tap()
        let sort = app.buttons["deck.sortToggle"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        let titleBefore = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'AGO' OR label == 'TODAY' OR label == 'YESTERDAY'")).firstMatch.label
        sort.tap()
        sleep(1)
        attach(app, "sort-toggled")
        let titleAfter = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'AGO' OR label == 'TODAY' OR label == 'YESTERDAY'")).firstMatch.label
        XCTAssertNotEqual(titleBefore, titleAfter, "flipping the order should show a different (older) photo first")
        sort.tap() // back to newest first for other tests

        // Keep everything in Recents → finished → Redo from the result screen starts it over.
        let keep = app.buttons["keepButton"]
        for _ in 0..<10 { guard keep.exists else { break }; keep.tap(); usleep(300_000) }
        let redo = app.buttons["redo.button"]
        XCTAssertTrue(redo.waitForExistence(timeout: 5))
        attach(app, "finished-with-redo")
        redo.tap()
        app.alerts.buttons["Redo"].tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "Recents should be swipeable again after Redo")
        for _ in 0..<10 { guard keep.exists else { break }; keep.tap(); usleep(300_000) }
        if app.buttons["result.home"].waitForExistence(timeout: 3) { app.buttons["result.home"].tap() }

        // Press and hold the tile → Redo → confirm → toast.
        let tile = app.buttons["mode.recents"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.press(forDuration: 1.0)
        let menuItem = app.buttons["Redo Recents"]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 3))
        menuItem.tap()
        app.alerts.buttons["Redo"].tap()
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 3))
        attach(app, "redo-toast")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
