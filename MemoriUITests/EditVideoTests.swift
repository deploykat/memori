import XCTest

/// Named to run before SwipeFlowTests, which deletes photos (possibly the seeded videos).
final class EditVideoTests: XCTestCase {
    func testCompressThenTrim() throws {
        let app = XCUIApplication()
        // Earlier tests may have swiped past the videos; start from a clean slate.
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES", "-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        // Categories is a lazy grid: Large Videos only exists once scrolled into view.
        let videos = app.buttons["mode.videos"]
        for _ in 0..<3 where !videos.waitForExistence(timeout: 2) { app.swipeUp() }
        videos.tap()
        let info = app.buttons["rail.info"]
        XCTAssertTrue(info.waitForExistence(timeout: 8))
        let tally = { app.staticTexts["tally.deleted"].label }

        // Compress the biggest video (12 Mbit/s H.264 → HEVC 1080p should shrink it).
        info.tap()
        app.buttons["info.compress"].tap()
        let run = app.buttons["compress.run"]
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        attach(app, "compress-sheet")
        run.tap()
        // The sheet closes right away and the export runs in the background.
        XCTAssertTrue(run.waitForNonExistence(timeout: 3), "compress sheet should close immediately")
        XCTAssertTrue(tally().hasPrefix("1 deleted"), "original should be swiped as delete, tally: \(tally())")
        XCTAssertTrue(app.descendants(matching: .any)["edit.progress"].waitForExistence(timeout: 5), "background progress pill")
        attach(app, "compressing-in-background")
        // The simulator encodes HEVC on the CPU; pause the next video's autoplay so the export isn't starved.
        let playPause = app.buttons["video.playPause"]
        if playPause.waitForExistence(timeout: 3) { playPause.tap() }
        let toast = app.staticTexts["toast"]
        let compressed = Date().addingTimeInterval(180)
        while !(toast.exists && toast.label.hasPrefix("Compressed copy saved")), Date() < compressed { sleep(1) }
        attach(app, "after-compress")
        XCTAssertTrue(toast.exists && toast.label.hasPrefix("Compressed copy saved"), "compress should finish in the background")

        // Trim the next video to roughly its first half.
        XCTAssertTrue(info.waitForExistence(timeout: 8))
        info.tap()
        app.buttons["info.trim"].tap()
        XCTAssertTrue(app.buttons["trim.save"].waitForExistence(timeout: 5))
        let handle = app.descendants(matching: .any)["trim.end"]
        let grab = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.1, thenDragTo: grab.withOffset(CGVector(dx: -150, dy: 0)))
        attach(app, "trim-sheet")
        XCTAssertNotEqual(app.staticTexts["trim.length"].label, "New length 0:06")
        app.buttons["trim.save"].tap()
        // A passthrough trim finishes in about a second and its toast lasts 2.5 s: watch for it right away,
        // before checking the Review screen.
        let trimmed = Date().addingTimeInterval(60)
        var sawTrimToast = false
        while !sawTrimToast, Date() < trimmed {
            sawTrimToast = toast.exists && toast.label.hasPrefix("Trimmed copy saved")
            if !sawTrimToast { usleep(200_000) }
        }
        attach(app, "after-trim")
        XCTAssertTrue(app.buttons["trim.save"].waitForNonExistence(timeout: 3), "trim sheet should close immediately")
        // Both originals were swiped as deletes; the two-video deck is done, so Review opens.
        let confirm = app.buttons["review.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(confirm.label.contains("Delete 2"), confirm.label)
        XCTAssertTrue(sawTrimToast, "trim should finish in the background")
    }

    func testHideThenUndo() throws {
        let app = launchVideos()
        let counter = { (app: XCUIApplication) in
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '0/'")).firstMatch
        }
        let before = counter(app).label
        app.buttons["rail.info"].tap()
        let hide = app.buttons["info.hide"]
        // Last tile of the sheet's lazy grid: scroll (or expand the sheet) until it exists.
        for _ in 0..<3 where !hide.waitForExistence(timeout: 2) { app.swipeUp() }
        hide.tap()
        // iOS asks first ("Allow “Memori” to hide this video?"); the card stays until it's allowed.
        XCTAssertFalse(app.staticTexts["tally.kept"].exists, "nothing moves before the system prompt is answered")
        allowSystemPrompt(app, "Hide")
        // The toast only lasts 2.5 s, so catch it before checking the tally.
        let hidden = app.staticTexts.matching(NSPredicate(format: "identifier == 'toast' AND label == 'Hidden'")).firstMatch
        XCTAssertTrue(hidden.waitForExistence(timeout: 5), "Hidden toast")
        XCTAssertTrue(app.staticTexts["tally.kept"].waitForExistence(timeout: 5), "hide counts as a keep")
        attach(app, "after-hide")

        // Undo brings the card back and unhides it, so the seeded library is left as it was.
        app.buttons["undoButton"].tap()
        XCTAssertTrue(app.staticTexts["tally.kept"].waitForNonExistence(timeout: 3), "the hide is undone")
        allowSystemPrompt(app, nil)
        attach(app, "after-undo")

        // Really unhidden: a fresh launch finds as many videos as before.
        app.terminate()
        let again = launchVideos()
        XCTAssertTrue(counter(again).waitForExistence(timeout: 5))
        XCTAssertEqual(counter(again).label, before, "the undone video should be back in Large Videos")
    }

    func testHideDeclinedDoesNothing() throws {
        let app = launchVideos()
        app.buttons["rail.info"].tap()
        let hide = app.buttons["info.hide"]
        for _ in 0..<3 where !hide.waitForExistence(timeout: 2) { app.swipeUp() }
        hide.tap()
        allowSystemPrompt(app, "Don’t Allow")
        XCTAssertFalse(app.staticTexts["tally.kept"].waitForExistence(timeout: 3), "declining keeps the card where it was")
        XCTAssertFalse(app.staticTexts["toast"].exists, "declining isn't an error")
        attach(app, "after-decline")
    }

    func testSplitVideo() throws {
        let app = launchVideos()
        app.buttons["rail.info"].tap()
        XCTAssertTrue(app.buttons["info.split"].waitForExistence(timeout: 5))
        app.buttons["info.split"].tap()
        let save = app.buttons["split.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        attach(app, "split-sheet")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 3), "split sheet should close immediately")
        XCTAssertTrue(app.staticTexts["tally.deleted"].label.hasPrefix("1 deleted"), "original should be swiped as delete")
        let toast = app.staticTexts["toast"]
        let deadline = Date().addingTimeInterval(60)
        while !(toast.exists && toast.label == "Split into 2 clips"), Date() < deadline { sleep(1) }
        attach(app, "after-split")
        XCTAssertTrue(toast.exists && toast.label == "Split into 2 clips", "split should finish in the background")
    }

    private func launchVideos() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", "YES", "-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        let videos = app.buttons["mode.videos"]
        for _ in 0..<3 where !videos.waitForExistence(timeout: 2) { app.swipeUp() }
        videos.tap()
        XCTAssertTrue(app.buttons["rail.info"].waitForExistence(timeout: 8))
        attach(app, "deck-start")
        return app
    }

    /// Taps the allowing button of the Photos permission prompt, which runs out of process (SpringBoard).
    /// `label` nil = optional prompt (e.g. unhide): tap "Unhide"/"Show"/"Allow" if one appears.
    private func allowSystemPrompt(_ app: XCUIApplication, _ label: String?) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = label.map { $0 == "Don’t Allow" ? [$0, "Don't Allow"] : [$0] } ?? ["Unhide", "Show", "Allow"]
        let deadline = Date().addingTimeInterval(label == nil ? 3 : 8)
        repeat {
            for root in [springboard, app] {
                for l in labels where root.buttons[l].exists && root.buttons[l].isHittable {
                    root.buttons[l].tap()
                    return
                }
            }
            usleep(300_000)
        } while Date() < deadline
        if label != nil {
            let a = XCTAttachment(string: springboard.debugDescription)
            a.name = "springboard-tree"
            a.lifetime = .keepAlways
            add(a)
            XCTFail("no system prompt to allow")
        }
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
