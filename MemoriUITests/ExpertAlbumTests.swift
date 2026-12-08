import XCTest

/// File one photo into an album (a fresh album created by `-debugSeedAlbum`), then Expert's Album filter shows only the album.
final class ExpertAlbumTests: XCTestCase {
    func testAlbumFilterShowsOnlyAlbumPhotos() {
        let name = "Expert \(UUID().uuidString.prefix(6))" // a fresh, empty album every run
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES", "-debugSeedAlbum", name]
        app.launch()
        app.grantPhotosIfNeeded()
        let random = app.buttons["mode.random"]
        XCTAssertTrue(random.waitForExistence(timeout: 10))
        random.tap()
        XCTAssertTrue(app.otherElements["card.top"].waitForExistence(timeout: 5))
        sleep(1)

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)))
        let row = app.descendants(matching: .any)["albumPicker.row.\(name)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Added to \(name)'")).firstMatch.waitForExistence(timeout: 5))

        // Back to the tab bar.
        let back = app.buttons["deck.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let expert = app.tabBars.buttons["Magic"]
        XCTAssertTrue(expert.waitForExistence(timeout: 8))
        expert.tap()

        // The last query is remembered between launches: start from the defaults.
        let reset = app.buttons["Reset filters"]
        for _ in 0..<8 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        for _ in 0..<4 { app.swipeDown() }
        let album = app.buttons["lab.album"]
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        album.tap()
        let option = app.buttons[name]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()

        // The filed photo counts as swiped, so include swiped photos.
        let swiped = app.switches["Include already swiped"]
        for _ in 0..<6 where !swiped.isHittable { app.swipeUp() }
        swiped.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() // the knob, not the label
        app.swipeDown(); app.swipeDown(); app.swipeDown()

        let go = app.buttons["lab.start"]
        let expected = "Swipe 1 item"
        let deadline = Date().addingTimeInterval(15)
        while !go.label.hasPrefix(expected), Date() < deadline { usleep(300_000) }
        XCTAssertTrue(go.label.hasPrefix(expected), go.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "expert-album"
        shot.lifetime = .keepAlways
        add(shot)
        go.tap()
        // The filed photo is already swiped; "Include already swiped" puts it in the deck.
        let card = app.otherElements["card.top"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertFalse((card.value as? String ?? "").isEmpty)

        // Expert remembers its query across launches: clear the album so later tests see all photos.
        app.buttons["deck.back"].tap()
        for _ in 0..<8 where !reset.isHittable { app.swipeUp() }
        reset.tap()
    }
}

/// Re-swiping a trashed photo in Expert ("Include already swiped") and undoing must put it back in Trash.
final class ExpertReswipeUndoTests: XCTestCase {
    func testUndoOfReswipeRestoresTrash() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        // Trash the newest photo (Recents is newest first, like Expert's default order).
        let recents = app.buttons["mode.recents"]
        XCTAssertTrue(recents.waitForExistence(timeout: 10))
        recents.tap()
        let delete = app.buttons["deleteButton"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        app.buttons["session.deletedSize"].tap()
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()

        // Expert with swiped photos included: it is the top card again. Keep it, then undo.
        let expert = app.tabBars.buttons["Magic"]
        XCTAssertTrue(expert.waitForExistence(timeout: 8))
        expert.tap()
        let reset = app.buttons["Reset filters"]
        for _ in 0..<8 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        let swiped = app.switches["Include already swiped"]
        for _ in 0..<6 where !swiped.isHittable { app.swipeUp() }
        swiped.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let go = app.buttons["lab.start"]
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        go.tap()
        XCTAssertTrue(app.otherElements["card.top"].waitForExistence(timeout: 8))
        app.buttons["keepButton"].tap()
        let undo = app.buttons["undoButton"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(app.otherElements["card.top"].waitForExistence(timeout: 5))
        app.buttons["deck.back"].tap()
        // Clear the remembered query for later tests.
        for _ in 0..<8 where !reset.isHittable { app.swipeUp() }
        reset.tap()

        app.tabBars.buttons["Memories"].tap()
        app.buttons["mode.trash"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "trash.thumb")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 5), "the undone re-swipe is back in Trash")
        XCTAssertEqual(thumbs.count, 1)
    }
}
