import XCTest

final class NewFeaturesTests: XCTestCase {
    func testRecentsRailInfoDuplicatesNoPeople() throws {
        let app = XCUIApplication()
        // Earlier tests may have decided on the duplicate photos; start clean.
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES", "-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        XCTAssertTrue(app.buttons["mode.recents"].waitForExistence(timeout: 10))
        sleep(3) // let the duplicate scan run
        attach(app, "home")

        // Recents deck: header, rail, info sheet
        app.buttons["mode.recents"].tap()
        XCTAssertTrue(app.buttons["rail.info"].waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "recents-deck")
        // Like syncs with Photos favorites; the first like explains that once.
        app.buttons["rail.favorite"].tap()
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 3))
        attach(app, "like-toast")
        app.buttons["rail.info"].tap()
        XCTAssertTrue(app.staticTexts["Information"].waitForExistence(timeout: 5))
        sleep(2)
        attach(app, "info-sheet")
        app.swipeDown(velocity: .fast)
        sleep(1)

        // swipe through recents until the video shows up
        for _ in 0..<5 {
            // Stop at the video, or when the deck runs out (earlier tests may have used up Recents).
            if app.buttons["rail.mute"].exists || !app.buttons["keepButton"].exists { break }
            app.buttons["keepButton"].tap()
            usleep(400_000)
        }
        if app.buttons["rail.mute"].exists {
            sleep(2)
            attach(app, "video-card")
        }
        if app.buttons["result.home"].exists {
            attach(app, "recents-result")
            app.buttons["result.home"].tap()
        } else {
            app.buttons["deck.back"].tap()
        }

        // Duplicates
        app.buttons["mode.duplicates"].tap()
        let delete = app.buttons.matching(NSPredicate(format: "label CONTAINS 'DELETE'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 20))
        sleep(1)
        attach(app, "duplicates")
        // Press and hold → large preview with keep/delete action
        app.buttons["dup.tile"].firstMatch.press(forDuration: 1.2)
        let action = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'This One'")).firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        attach(app, "duplicates-preview")
        action.tap() // the menu action flips keep/delete and closes the preview
        let closed = Date().addingTimeInterval(5)
        while action.exists, Date() < closed { usleep(200_000) }
        sleep(1)
        // Flip it back: if that tile was the only DEL, everything is now KEEP and DELETE is (correctly) disabled.
        app.buttons["dup.tile"].firstMatch.tap()
        sleep(1)
        // After the preview, the group must still respond (regression: grid stuck mid-drag).
        let groupsLeft = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'left'")).firstMatch
        let before = groupsLeft.label
        delete.tap()
        sleep(1)
        XCTAssertNotEqual(groupsLeft.label, before, "delete after long-press preview did nothing")
        attach(app, "duplicates-after")
        // Leaving with photos marked for deletion asks to confirm, like other decks.
        // (If that was the last group, the review opens by itself.)
        if app.buttons["duplicates.back"].waitForExistence(timeout: 2) { app.buttons["duplicates.back"].tap() }
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        attach(app, "duplicates-review")
        later.tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))

        // Progress tab: overall %, month heatmap, weekly chart, biggest wins
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["progress.percent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["win.Large Videos"].waitForExistence(timeout: 30), "biggest wins should list videos")
        attach(app, "progress")
        app.buttons["win.Large Videos"].tap()
        XCTAssertTrue(app.buttons["deck.back"].waitForExistence(timeout: 5))
        app.buttons["deck.back"].tap()
        app.tabBars.buttons["Memories"].tap()

        // No People: 75 seeded images + 6 simulator stock photos, minus the one portrait = 80.
        let noPeople = app.buttons["mode.noPeople"]
        let deadline = Date().addingTimeInterval(180)
        while (noPeople.value as? String) != "ready", Date() < deadline { sleep(1) }
        XCTAssertEqual(noPeople.value as? String, "ready", "people scan did not finish")
        noPeople.tap()
        let header = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '/' AND label CONTAINS '%'")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        attach(app, "no-people")
        XCTAssertTrue(header.label.contains("/80 ·"), "expected 80 photos without people, got \(header.label)")
        app.buttons["deck.back"].tap()

    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
