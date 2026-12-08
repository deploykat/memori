import XCTest

extension XCUIApplication {
    /// Gets past the in-app permission screen and the system Photos prompt, retrying until Home shows.
    /// If access was denied earlier (e.g. by a stray tap), resets it and relaunches.
    func grantPhotosIfNeeded(timeout: TimeInterval = 40) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(timeout)
        var resets = 0
        while Date() < deadline {
            if buttons["mode.random"].exists { return }
            if buttons["Open Settings"].exists, resets < 2 {
                resets += 1
                resetAuthorizationStatus(for: .photos)
                launch()
                continue
            }
            for label in ["Allow Full Access", "Allow Access to All Photos", "Allow"] {
                let b = springboard.buttons[label]
                if b.exists { b.tap(); break }
            }
            if buttons["Allow Access"].exists { buttons["Allow Access"].tap() }
            _ = buttons["mode.random"].waitForExistence(timeout: 1)
        }
    }
}

extension XCUIApplication {
    /// Launch args that skip the first-run intro and mark every coach mark as seen,
    /// so tests that aren't about onboarding land on the usual permission / Home flow.
    /// Also opens Home → Categories so every tile is on screen (it's collapsed by default).
    static let skipIntro = introDone + ["-home.categoriesOpen", "YES"]
    static let introDone = ["-memori.onboarding.done", "YES",
                            "-memori.tips.seen", "swipeDownAlbum,share,trashSafe,homeCategories"]
}
