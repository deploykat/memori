import XCTest

final class HistoryTests: XCTestCase {
    func testSeenPhotosListedOpenAndClear() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        // Keep one, delete one: the photo now on top was only seen, so it goes with Keep.
        app.buttons["mode.random"].tap()
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap(); usleep(400_000)
        app.buttons["deleteButton"].tap(); usleep(400_000)
        app.buttons["deck.back"].tap()
        laterInReview(app)

        attach(app, "home-history-button")
        app.buttons["home.history"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "history.thumb")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(thumbs.count, 2)
        attach(app, "history-keep")
        app.buttons["Delete"].tap()
        XCTAssertTrue(waitForCount(thumbs, 1))
        attach(app, "history-delete")
        app.buttons["Keep"].tap()
        XCTAssertTrue(waitForCount(thumbs, 2))

        thumbs.element(boundBy: 1).tap()
        let close = app.buttons["history.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["history.share"].exists)
        sleep(1)
        attach(app, "history-viewer")
        close.tap()

        app.buttons["history.clear"].tap()
        let confirm = app.buttons["history.clearConfirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No history yet"].waitForExistence(timeout: 3))
        attach(app, "history-empty")
    }

    /// Trash → Swipe to Restore: the restored photo moves from Delete to Keep.
    func testTrashSwipeRecordsAndRestoredMovesToKeep() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        app.buttons["mode.random"].tap()
        let delete = app.buttons["deleteButton"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap(); usleep(400_000)
        delete.tap(); usleep(400_000)
        app.buttons["deck.back"].tap()
        laterInReview(app)

        // Clear, so only what Swipe to Restore shows ends up in History.
        app.buttons["home.history"].tap()
        app.buttons["history.clear"].tap()
        app.buttons["history.clearConfirm"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No history yet"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()

        for _ in 0..<3 where !app.buttons["mode.trash"].isHittable { app.swipeUp() }
        app.buttons["mode.trash"].tap()
        app.buttons["trash.swipe"].tap()
        let restore = app.buttons["trashSwipe.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap(); usleep(500_000)
        app.buttons["trashSwipe.back"].tap()
        app.navigationBars.buttons.firstMatch.tap()

        for _ in 0..<3 where !app.buttons["home.history"].isHittable { app.swipeDown() }
        app.buttons["home.history"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "history.thumb")
        XCTAssertTrue(waitForCount(thumbs, 1), "restored photo is under Keep")
        app.buttons["Delete"].tap()
        XCTAssertTrue(waitForCount(thumbs, 1), "the one still in Trash is under Delete")
    }

    func testVideoPlaysInViewer() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES",
                                                           "-mediaFilter", "videos"]
        app.launch()
        app.grantPhotosIfNeeded()

        app.buttons["mode.random"].tap()
        XCTAssertTrue(app.buttons["rail.mute"].waitForExistence(timeout: 8))
        app.buttons["deck.back"].tap()

        app.buttons["home.history"].tap()
        let thumb = app.descendants(matching: .any).matching(identifier: "history.thumb").firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        thumb.tap()
        XCTAssertTrue(app.buttons["video.playPause"].waitForExistence(timeout: 10))
        attach(app, "history-video")
    }

    /// Leaving a deck with deletes opens the review; "Later" keeps them in Trash.
    private func laterInReview(_ app: XCUIApplication) {
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()
        XCTAssertTrue(app.buttons["home.history"].waitForExistence(timeout: 5))
    }

    private func waitForCount(_ q: XCUIElementQuery, _ n: Int, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if q.count == n { return true }
            usleep(200_000)
        }
        return q.count == n
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
