import XCTest

final class OnboardingTests: XCTestCase {
    func testFirstLaunchFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-memori.onboarding.done", "NO", "-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()

        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        // First page: pick a theme. Try Winter Night, then settle on Autumn Sakura so later tests keep the default.
        let sakura = app.buttons["onboarding.theme.autumn"], winter = app.buttons["onboarding.theme.winterNight"]
        XCTAssertTrue(sakura.exists && winter.exists)
        winter.tap()
        XCTAssertTrue(app.buttons["onboarding.theme.winterNight"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["onboarding.theme.winterNight"].isSelected)
        attach(app, "onboarding-theme-winter")
        app.buttons["onboarding.theme.autumn"].tap()
        XCTAssertTrue(app.buttons["onboarding.theme.autumn"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["onboarding.theme.autumn"].isSelected)
        attach(app, "onboarding-theme-sakura")
        next.tap()
        attach(app, "onboarding-intro-1")
        next.tap()
        sleep(2) // let the mini-card demo loop a little
        attach(app, "onboarding-intro-2")
        next.tap()
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        attach(app, "onboarding-intro-3")
        start.tap()

        let title = app.staticTexts["firstMemory.title"]
        app.allowPhotosUntil(title)
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(title.label.contains("Your first memory is"), title.label)

        let go = app.buttons["firstMemory.go"]
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: go)
        wait(for: [enabled], timeout: 30)
        sleep(1) // the reveal flip
        attach(app, "onboarding-reveal")
        go.tap()

        let card = app.otherElements["card.top"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        sleep(1)
        attach(app, "onboarding-deck-first") // the same photo the reveal showed
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.45)))

        let coach = app.descendants(matching: .any)["coach.swipeDownAlbum"]
        XCTAssertTrue(coach.waitForExistence(timeout: 5))
        attach(app, "onboarding-coach")
        coach.tap()
        XCTAssertTrue(coach.waitForNonExistence(timeout: 3))

        // Onboarding is remembered: a plain relaunch goes straight Home.
        app.terminate()
        app.launchArguments = ["-debugNoScan", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["onboarding.next"].exists)
    }

    func testReplayIntro() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES", "-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))

        app.tabBars.buttons["Settings"].tap()
        let replay = app.buttons["settings.replayIntro"]
        for _ in 0..<6 where !replay.isHittable { app.swipeUp() }
        replay.tap()

        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.theme.autumn"].exists, "the replay starts at the theme page too")
        next.tap()
        next.tap()
        next.tap()
        app.buttons["onboarding.start"].tap()
        // Access is already granted, so the intro goes straight to the first memory.
        XCTAssertTrue(app.staticTexts["firstMemory.title"].waitForExistence(timeout: 10))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

extension XCUIApplication {
    /// After the intro's Start: answers the in-app and system Photos prompts until `target` shows.
    func allowPhotosUntil(_ target: XCUIElement, timeout: TimeInterval = 40) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !target.exists {
            for label in ["Allow Full Access", "Allow Access to All Photos", "Allow"] {
                let b = springboard.buttons[label]
                if b.exists { b.tap(); break }
            }
            if buttons["Allow Access"].exists { buttons["Allow Access"].tap() }
            _ = target.waitForExistence(timeout: 1)
        }
    }
}
