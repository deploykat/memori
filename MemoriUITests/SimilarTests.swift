import XCTest

final class SimilarTests: XCTestCase {
    /// The seed has 3 reframed shots of one scene, 90 s apart, plus exact and near copies: Similar groups them
    /// (Duplicates was removed; its near-identical shots land here too). Every photo shown goes to History → Keep.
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
        attach(app, "similar")
        // Keep all, group after group: nothing is deleted.
        let keepAll = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'KEEP' AND label CONTAINS 'all'")).firstMatch
        let done = app.staticTexts["No Similar Left"]
        var shown = 0
        var sawReframed = false
        for _ in 0..<10 where !done.exists {
            guard keepAll.waitForExistence(timeout: 60) else { break }
            let n = app.buttons.matching(identifier: "dup.tile").count
            if app.staticTexts["3 similar photos"].exists { sawReframed = true }
            shown += n
            keepAll.tap()
            _ = done.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(done.waitForExistence(timeout: 60))
        XCTAssertTrue(sawReframed, "the 3 reframed shots form one group")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["home.history"].waitForExistence(timeout: 5))
        app.buttons["home.history"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "history.thumb")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(thumbs.count, shown, "every photo shown in Similar is in History → Keep")
        attach(app, "similar-history")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
