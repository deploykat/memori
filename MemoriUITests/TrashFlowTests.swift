import XCTest

final class TrashFlowTests: XCTestCase {
    func testSelectRestoreAndSwipeToRestore() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        // Put 4 photos in the trash
        app.buttons["mode.random"].tap()
        let delete = app.buttons["deleteButton"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        for _ in 0..<4 { delete.tap(); usleep(400_000) }
        attach(app, "deck-header-trash")
        // The deleted-size chip (in the header's subtitle line) opens the review, same as back.
        app.buttons["session.deletedSize"].tap()
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()

        // Tapping selects instead of restoring
        for _ in 0..<3 where !app.buttons["mode.trash"].isHittable { app.swipeUp() }
        app.buttons["mode.trash"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "trash.thumb")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(thumbs.count, 4)
        thumbs.element(boundBy: 0).tap()
        let restoreSelected = app.buttons["trash.restoreSelected"]
        XCTAssertTrue(restoreSelected.waitForExistence(timeout: 2))
        XCTAssertEqual(thumbs.count, 4, "tap must only select")
        attach(app, "trash-selected")
        restoreSelected.tap()
        sleep(1)
        XCTAssertEqual(thumbs.count, 3)

        // Swipe to Restore: right restores, left keeps it in the trash
        app.buttons["trash.swipe"].tap()
        let restore = app.buttons["trashSwipe.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        attach(app, "trash-swipe")
        restore.tap(); usleep(500_000)
        app.buttons["trashSwipe.keep"].tap(); usleep(500_000)
        app.buttons["trashSwipe.keep"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3))
        attach(app, "trash-swipe-done")
        app.buttons["Done"].tap()
        sleep(1)
        XCTAssertEqual(thumbs.count, 2)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
