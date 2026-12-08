import XCTest

final class MediaFilterTests: XCTestCase {
    private func launch(_ args: [String], supporter: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", supporter ? "YES" : "NO", "-debugResetData", "YES"] + args
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        return app
    }

    func testVideosOnlyShowsVideos() {
        let app = launch(["-mediaFilter", "videos"])
        XCTAssertFalse(app.buttons["mode.screenshots"].exists)
        XCTAssertTrue(app.buttons["mode.videos"].exists)
        app.buttons["mode.random"].tap()
        XCTAssertTrue(app.buttons["rail.mute"].waitForExistence(timeout: 5), "first Random card should be a video")
    }

    func testPhotosOnlyHasNoVideos() {
        let app = launch(["-mediaFilter", "photos"])
        XCTAssertFalse(app.buttons["mode.videos"].exists)
        app.buttons["mode.random"].tap()
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        for _ in 0..<12 {
            XCTAssertFalse(app.buttons["rail.mute"].exists, "a video showed up in Photos-only mode")
            guard keep.exists else { break }
            keep.tap()
            usleep(300_000)
        }
    }

    func testChangingSettingUpdatesHome() {
        let app = launch([])
        XCTAssertTrue(app.buttons["mode.screenshots"].exists)
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Videos"].tap()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.buttons["mode.videos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mode.screenshots"].exists)
        // Leave the default for the other tests.
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Both"].tap()
    }
}
