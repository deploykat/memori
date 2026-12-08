import XCTest

final class SimilarTests: XCTestCase {
    /// The seed has 3 reframed shots of one scene, 90 s apart: Similar groups them (Duplicates doesn't).
    func testSimilarGroupResolves() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()

        let tile = app.buttons["mode.similar"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let delete = app.buttons.matching(NSPredicate(format: "label CONTAINS 'DELETE'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 60), "no Similar group found")
        XCTAssertTrue(app.staticTexts["3 similar photos"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "dup.tile").count, 3)
        attach(app, "similar")
        // Keep all: the group is resolved without deleting anything.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'KEEP' AND label CONTAINS 'all'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No Similar Left"].waitForExistence(timeout: 60))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
