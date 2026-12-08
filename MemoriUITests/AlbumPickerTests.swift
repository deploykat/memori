import XCTest

/// Swipe down on a card → album picker. Needs an album named "Seed Album", which the app creates
/// itself under `-debugSeedAlbum` (simctl can't make albums).
final class AlbumPickerTests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES", "-debugSeedAlbum", "Seed Album"] + extra
        app.launch()
        app.grantPhotosIfNeeded()
        let random = app.buttons["mode.random"]
        XCTAssertTrue(random.waitForExistence(timeout: 10))
        random.tap()
        XCTAssertTrue(topCard(app).waitForExistence(timeout: 5))
        sleep(1)
        return app
    }

    private func topCard(_ app: XCUIApplication) -> XCUIElement { app.otherElements["card.top"] }
    private func topID(_ app: XCUIApplication) -> String { topCard(app).value as? String ?? "" }
    private func picker(_ app: XCUIApplication) -> XCUIElement { app.otherElements["albumPicker"] }
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func swipeDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
    }

    private func waitForTop(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if topID(app) == id { return true }
            usleep(200_000)
        }
        return false
    }

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    func testSwipeDownOpensPickerAndFiles() {
        let app = launch()
        let first = topID(app)
        XCTAssertFalse(first.isEmpty)
        swipeDown(app)
        XCTAssertTrue(picker(app).waitForExistence(timeout: 5))
        let row = element(app, "albumPicker.row.Seed Album")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Added to Seed Album'")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertTrue(topCard(app).waitForExistence(timeout: 5))
        XCTAssertNotEqual(topID(app), first, "the next card is on top")
    }

    func testCancelRestoresCard() {
        let app = launch()
        let first = topID(app)
        swipeDown(app)
        XCTAssertTrue(picker(app).waitForExistence(timeout: 5))
        XCTAssertNotEqual(topID(app), first)
        element(app, "albumPicker.cancel").tap()
        XCTAssertTrue(waitForGone(picker(app)))
        XCTAssertTrue(waitForTop(app, first), "cancel brings the card back")
    }

    func testDismissRestoresCard() {
        let app = launch()
        let first = topID(app)
        swipeDown(app)
        let sheet = picker(app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sleep(1)
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.0)))
        XCTAssertTrue(waitForGone(sheet))
        XCTAssertTrue(waitForTop(app, first), "dismissing brings the card back")
    }

    /// Opens the picker through the tally button, reads Seed Album's photo count, then cancels.
    private func seedCount(_ app: XCUIApplication) -> Int {
        app.buttons["tally.album"].tap()
        let row = element(app, "albumPicker.row.Seed Album")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let count = Int(row.value as? String ?? "") ?? -1
        element(app, "albumPicker.cancel").tap()
        XCTAssertTrue(waitForGone(picker(app)))
        return count
    }

    func testUndoRemovesFromAlbum() {
        let app = launch()
        let before = seedCount(app)
        XCTAssertGreaterThanOrEqual(before, 0)
        let first = topID(app)

        swipeDown(app)
        let row = element(app, "albumPicker.row.Seed Album")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(waitForGone(picker(app)))
        XCTAssertEqual(seedCount(app), before + 1, "the photo is in the album")

        app.buttons["undoButton"].tap()
        XCTAssertTrue(waitForTop(app, first), "undo brings the filed photo back")
        sleep(1) // the Photos removal is async
        XCTAssertEqual(seedCount(app), before, "undo takes it back out of the album")
        XCTAssertTrue(waitForTop(app, first))
    }

    func testNewAlbumWhenNoneExist() {
        let app = launch(["-debugNoUserAlbums", "YES"])
        let first = topID(app)
        swipeDown(app)
        XCTAssertTrue(picker(app).waitForExistence(timeout: 5))
        let new = element(app, "albumPicker.new")
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'albumPicker.row.'"))
        XCTAssertEqual(rows.count, 0, "no albums listed, only New album…")
        new.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Trip")
        app.alerts.buttons["Create"].tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Added to Trip'")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 8))
        XCTAssertNotEqual(topID(app), first)
    }
}
