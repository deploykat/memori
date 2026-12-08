import XCTest

/// v1: videos are free (`SupporterStore.videosNeedPack == false`); the pack only carries icons and the galaxy star.
final class SupporterGateTests: XCTestCase {
    private func launch(_ flag: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", flag, "-debugResetData", "YES"] + extra
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        // The videos tile sits near the bottom of a lazy grid: scroll so it is created.
        app.swipeUp()
        return app
    }

    func testFreeUserVideosDeckOpens() {
        let app = launch("NO", ["-mediaFilter", "both"])
        XCTAssertFalse(app.buttons["mode.videos.locked"].exists, "videos are not locked in v1")
        XCTAssertTrue(app.buttons["mode.screenshots"].exists, "photo tiles stay")
        let videos = app.buttons["mode.videos"]
        XCTAssertTrue(videos.waitForExistence(timeout: 5))
        videos.tap()
        XCTAssertTrue(app.buttons["rail.mute"].waitForExistence(timeout: 8), "videos deck starts on a video")
    }

    func testFreeSettingsAndMagicPickVideosWithoutSheet() {
        let app = launch("NO")
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Videos"].tap()
        XCTAssertFalse(app.buttons["pack.buy"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Videos"].isSelected)
        app.buttons["Photos"].tap()
        app.tabBars.buttons["Magic"].tap()
        app.buttons["Videos"].tap()
        XCTAssertFalse(app.buttons["pack.buy"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Videos"].isSelected)
    }
}
