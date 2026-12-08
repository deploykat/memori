import XCTest

final class AnalysisModesTests: XCTestCase {
    private func total(_ app: XCUIApplication) -> Int {
        let header = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '/' AND label CONTAINS '%'")).firstMatch
        guard header.waitForExistence(timeout: 5) else { return -1 }
        // "3/72 · 4%"
        let parts = header.label.split(separator: "/")
        return Int(parts.last?.split(separator: " ").first ?? "") ?? -1
    }

    func testBlurrySavedDocumentsAndBursts() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        let blurry = app.buttons["mode.lowQuality"]
        XCTAssertTrue(blurry.waitForExistence(timeout: 5))
        let deadline = Date().addingTimeInterval(240)
        while (blurry.value as? String) != "ready", Date() < deadline { sleep(2) }
        XCTAssertEqual(blurry.value as? String, "ready", "analysis did not finish")
        XCTAssertTrue(app.buttons["mode.documents"].exists)
        XCTAssertTrue(app.buttons["mode.bursts"].exists)
        attach(app, "home")

        // Vision's aesthetics model can't run in the simulator, so Blurry/Documents stay empty here;
        // only check the screen opens. (Scoring was calibrated on macOS with the same API.)
        blurry.tap()
        attach(app, "blurry")
        XCTAssertTrue(app.buttons["deck.back"].waitForExistence(timeout: 5))
        app.buttons["deck.back"].tap()

        // Seeded images have no camera EXIF, so they count as saved from other apps.
        app.buttons["mode.savedFromApps"].tap()
        XCTAssertGreaterThanOrEqual(total(app), 70)
        attach(app, "saved")
        app.buttons["deck.back"].tap()

        // No bursts in the simulator library.
        app.buttons["mode.bursts"].tap()
        XCTAssertTrue(app.staticTexts["No Bursts Left"].waitForExistence(timeout: 10))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
