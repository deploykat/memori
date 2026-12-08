import XCTest

/// Home, the swipe deck and Settings in every theme (Autumn Sakura light + dark). Only runs when asked:
/// `TEST_RUNNER_MEMORI_THEME_SHOTS=1 xcodebuild … -only-testing:MemoriUITests/ThemeShotsTests test`.
final class ThemeShotsTests: XCTestCase {
    func testThemeScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MEMORI_THEME_SHOTS"] == "1", "theme shots only")
        let looks: [(theme: String, appearance: String)] = [
            ("autumn", "light"), ("autumn", "dark"), ("winterNight", "light"),
        ]
        for look in looks {
            let app = XCUIApplication()
            app.launchArguments = XCUIApplication.skipIntro
                + ["-debugNoScan", "YES", "-theme", look.theme, "-appearance", look.appearance]
            app.launch()
            app.grantPhotosIfNeeded()
            let name = "\(look.theme)-\(look.appearance)"
            sleep(1)
            shot(app, "\(name)-home")

            app.buttons["mode.random"].tap()
            XCTAssertTrue(app.buttons["keepButton"].waitForExistence(timeout: 5))
            app.buttons["keepButton"].tap()
            sleep(1)
            shot(app, "\(name)-deck")
            app.buttons["deck.back"].tap()
            if !app.buttons["mode.random"].waitForExistence(timeout: 3) { app.buttons["deck.back"].tap() }

            app.tabBars.buttons["Settings"].tap()
            sleep(1)
            shot(app, "\(name)-settings")
            app.terminate()
        }
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
