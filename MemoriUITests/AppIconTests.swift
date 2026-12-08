import XCTest

final class AppIconTests: XCTestCase {
    private func launch(_ flag: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugSupporter", flag]
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()
        return app
    }

    private func reveal(_ el: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<10 where !el.exists || !el.isHittable { app.swipeUp() }
    }

    func testSupporterAppliesIcon() {
        let app = launch("YES")
        // "You have changed the icon" is a SpringBoard alert.
        let monitor = addUIInterruptionMonitor(withDescription: "icon changed") { alert in
            alert.buttons.firstMatch.tap()
            return true
        }
        defer { removeUIInterruptionMonitor(monitor) }
        let orange = app.buttons["settings.icon.orange"]
        reveal(orange, app)
        XCTAssertTrue(orange.isHittable)
        orange.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = springboard.alerts.buttons["OK"]
        if ok.waitForExistence(timeout: 3) { ok.tap() }
        app.tap() // lets the interruption monitor run if the alert was still up
        let outlined = app.buttons.matching(identifier: "settings.icon.orange")
            .matching(NSPredicate(format: "value == 'selected'")).firstMatch
        XCTAssertTrue(outlined.waitForExistence(timeout: 10), "orange is outlined after applying")
        // Put the default back so later runs start clean.
        let def = app.buttons["settings.icon.default"]
        def.tap()
        if ok.waitForExistence(timeout: 5) { ok.tap() }
    }

    func testFreeUserGetsPack() {
        let app = launch("NO")
        let black = app.buttons["settings.icon.black"]
        reveal(black, app)
        black.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pack.sheet"].waitForExistence(timeout: 5))
    }
}
