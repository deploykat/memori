import XCTest

final class SwipeFlowTests: XCTestCase {
    func testSwipeRemembersAndScores() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro
        app.launch()
        app.grantPhotosIfNeeded()

        let random = app.buttons["mode.random"]
        XCTAssertTrue(random.waitForExistence(timeout: 10))
        attach(app, "home")
        random.tap()

        let deleteButton = app.buttons["deleteButton"]
        let keepButton = app.buttons["keepButton"]
        XCTAssertTrue(keepButton.waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "deck")

        // Drag gestures on the card, then buttons
        let card = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        card.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.45)))
        card.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.45)))
        for i in 0..<10 { (i % 2 == 0 ? deleteButton : keepButton).tap() }
        attach(app, "after-swipes")
        app.buttons["undoButton"].tap()
        sleep(1)
        attach(app, "after-undo")

        // Leaving mid-deck with deletes → review → confirm → result
        app.buttons["deck.back"].tap()
        let confirmReview = app.buttons["review.confirm"]
        XCTAssertTrue(confirmReview.waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "review")
        app.buttons["review.thumb"].firstMatch.tap() // flip one delete back to keep
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'KEEP (6)'")).firstMatch.waitForExistence(timeout: 2))
        confirmReview.tap()
        tapSystemDelete(app)
        XCTAssertTrue(app.buttons["result.home"].waitForExistence(timeout: 8))
        sleep(1)
        attach(app, "result")
        app.buttons["result.home"].tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))
        attach(app, "home-after")

        // "Later" keeps deletes in the trash; the trash can still delete them
        app.buttons["mode.random"].tap()
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        deleteButton.tap()
        deleteButton.tap()
        app.buttons["deck.back"].tap()
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))
        // The trash tile is last in a lazy grid and can sit below the fold.
        for _ in 0..<3 where !app.buttons["mode.trash"].exists { app.swipeUp() }
        app.buttons["mode.trash"].tap()
        sleep(2)
        attach(app, "trash")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete All'")).firstMatch.tap()
        tapSystemDelete(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Freed'")).firstMatch.waitForExistence(timeout: 10))
        attach(app, "trash-deleted")
        app.navigationBars.buttons.element(boundBy: 0).tap() // back to Memories

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        attach(app, "relaunch")
    }

    func testPinchZoomDoesNotSwipeAndShowsSize() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro
        app.launch()
        app.grantPhotosIfNeeded()
        app.buttons["mode.random"].tap()
        let card = app.otherElements["card.top"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["card.size"].waitForExistence(timeout: 5))
        let progress = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '%'")).firstMatch.label
        card.pinch(withScale: 2.5, velocity: 2)
        sleep(1)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '%'")).firstMatch.label, progress, "pinch must not swipe")
        attach(app, "after-pinch")
    }

    /// Shaking undoes the last swipe. The simulator can't be shaken from a test, so a DEBUG-only button
    /// posts the same notification a real shake does.
    func testShakeUndoesLastSwipe() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugNoScan", "YES", "-debugShakeButton", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        app.buttons["mode.random"].tap()
        let card = app.otherElements["card.top"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        let first = card.value as? String ?? ""
        XCTAssertFalse(first.isEmpty)

        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.45)))
        XCTAssertTrue(waitForTop(app, { $0 != first }), "the swipe moves the deck on")
        XCTAssertTrue(app.staticTexts["tally.kept"].waitForExistence(timeout: 3), "the header counts the keep")

        app.buttons["debug.shake"].tap()
        XCTAssertTrue(waitForTop(app, { $0 == first }), "shake brings the same card back on top")
        XCTAssertFalse(app.staticTexts["tally.kept"].exists, "the keep is undone")
        attach(app, "after-shake")
    }

    /// Swiping a card up opens the share sheet for it. Sharing isn't a decision: the same card stays on top,
    /// nothing is counted and there's nothing to undo.
    func testSwipeUpOpensShare() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        app.buttons["mode.random"].tap()
        let card = app.otherElements["card.top"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        let first = card.value as? String ?? ""
        XCTAssertFalse(first.isEmpty)
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(keep.isHittable)
        XCTAssertFalse(app.buttons["undoButton"].isEnabled, "nothing to undo yet")

        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))

        // The share sheet runs in another process; it covers the bottom bar while it's up.
        let covered = expectation(for: NSPredicate(format: "isHittable == false"), evaluatedWith: keep)
        wait(for: [covered], timeout: 8)
        sleep(2)
        attach(app, "share-sheet")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap() // dimmed area above the sheet
        let back = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: keep)
        wait(for: [back], timeout: 5)

        XCTAssertEqual(card.value as? String, first, "the same card is still on top")
        XCTAssertFalse(app.staticTexts["tally.kept"].exists, "share is not a keep")
        XCTAssertFalse(app.staticTexts["tally.deleted"].exists, "share is not a delete")
        XCTAssertFalse(app.buttons["undoButton"].isEnabled, "share leaves nothing to undo")
        attach(app, "after-share")
    }

    private func waitForTop(_ app: XCUIApplication, _ match: (String) -> Bool, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if match(app.otherElements["card.top"].value as? String ?? "") { return true }
            usleep(200_000)
        }
        return false
    }

    /// Taps "Delete" on the system confirmation, retrying until the alert is actually gone
    /// (a tap during the alert's appear animation can be swallowed).
    private func tapSystemDelete(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(10)
        var tapped = false
        while Date() < deadline {
            let candidates = [springboard.alerts.buttons["Delete"], app.alerts.buttons["Delete"], springboard.buttons["Delete"]]
            if let button = candidates.first(where: { $0.exists }) {
                if button.isHittable { button.tap(); tapped = true }
                usleep(500_000)
            } else if tapped {
                return
            } else {
                usleep(200_000)
            }
        }
        XCTFail("system delete confirmation not handled")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
