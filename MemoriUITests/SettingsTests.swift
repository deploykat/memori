import XCTest

final class SettingsTests: XCTestCase {
    /// Settings → Share caption: toggle on and "How long ago" by default, with a live preview.
    /// (The Home "shared" counter only moves when a share sheet completes, which XCUITest can't drive;
    /// MemoriKit's SharedCounterTests cover the increment.)
    func testShareCaptionSettings() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.staticTexts["stat.shared"].waitForExistence(timeout: 5), "Home shows the shared stat")
        attach(app, "home-stats")

        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["settings.shareCaption"]
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.exists)
        XCTAssertEqual(toggle.value as? String, "1", "captions are on by default")

        let picker = app.buttons["settings.shareCaptionDetail"]
        XCTAssertTrue(picker.exists)
        XCTAssertTrue(picker.label.contains("How long ago"), picker.label)
        let preview = app.staticTexts["settings.shareCaptionPreview"]
        for _ in 0..<3 where !preview.isHittable { app.swipeUp() }
        XCTAssertTrue(preview.label.hasPrefix("Shared from Memori · 3 years ago"), preview.label)

        attach(app, "share-caption-settings")
    }

    /// Settings → About: open source, private, on-device, and a link to the source that opens Safari.
    func testAboutSectionLinksToSource() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()

        let link = app.buttons["settings.sourceCode"]
        for _ in 0..<10 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.isHittable)
        XCTAssertTrue(app.staticTexts["Open Source"].exists)
        XCTAssertTrue(app.staticTexts["GPL-3.0"].exists)
        XCTAssertTrue(app.staticTexts["100% Private"].exists)
        XCTAssertTrue(app.staticTexts["Photos never leave your iPhone"].exists)
        attach(app, "settings-about")

        link.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 10), "the link opens Safari")
        app.activate()
    }

    /// Appearance picker (Auto by default) switches to Dark and back; AMOLED is its own switch, off by default;
    /// Respect Silent Mode starts off.
    func testAppearanceAndSilentMode() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-respectSilentMode", "NO"]
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()
        let appearance = app.segmentedControls["settings.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        XCTAssertEqual(appearance.buttons.count, 3)
        XCTAssertTrue(appearance.buttons["Auto"].isSelected, "Auto is the default")
        let amoled = app.switches["settings.amoled"]
        XCTAssertEqual(amoled.value as? String, "0", "AMOLED is off by default")
        appearance.buttons["Dark"].tap()
        XCTAssertTrue(appearance.buttons["Dark"].isSelected)
        amoled.switches.firstMatch.tap()
        XCTAssertEqual(amoled.value as? String, "1")
        attach(app, "settings-dark-amoled")
        app.tabBars.buttons["Memories"].tap()
        attach(app, "home-dark-amoled")
        app.tabBars.buttons["Settings"].tap()
        app.switches["settings.amoled"].switches.firstMatch.tap()
        appearance.buttons["Auto"].tap()

        let silent = app.switches["settings.respectSilent"]
        for _ in 0..<4 where !silent.isHittable { app.swipeUp() }
        XCTAssertEqual(silent.value as? String, "0", "Respect Silent Mode is off by default")
    }

    /// Settings → Theme: two themes, Autumn Cat by default (with the cat on Home); Winter Night has the same
    /// Auto / Light / Dark choice in both light and dark. No `-theme` launch argument: it would pin the value for the whole run.
    func testThemePicker() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugNoScan", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        attach(app, "theme-home-sakura")
        app.tabBars.buttons["Settings"].tap()

        let sakura = app.buttons["settings.theme.autumn"]
        let winter = app.buttons["settings.theme.winterNight"]
        let appearance = app.segmentedControls["settings.appearance"]
        XCTAssertTrue(sakura.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings.theme.autumnCat"].exists, "Autumn Cat was dropped")
        XCTAssertFalse(app.buttons["settings.theme.deepSpace"].exists, "Deep Space isn't offered in v1")
        XCTAssertTrue(sakura.isSelected, "Autumn Cat is the default theme")
        XCTAssertFalse(winter.isSelected)
        attach(app, "theme-settings-sakura")

        winter.tap()
        XCTAssertTrue(app.buttons["settings.theme.winterNight"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.theme.winterNight"].isSelected)
        XCTAssertTrue(appearance.waitForExistence(timeout: 3))
        XCTAssertEqual(appearance.buttons.count, 3)
        appearance.buttons["Light"].tap()
        XCTAssertTrue(appearance.buttons["Light"].isSelected)
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))
        attach(app, "theme-home-winter-light")
        app.tabBars.buttons["Settings"].tap()
        appearance.buttons["Dark"].tap()
        app.tabBars.buttons["Memories"].tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))
        attach(app, "theme-home-winter-dark")
        app.tabBars.buttons["Settings"].tap()
        attach(app, "theme-settings-winter")

        app.buttons["settings.theme.autumn"].tap()
        XCTAssertTrue(sakura.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.theme.autumn"].isSelected)
        appearance.buttons["Auto"].tap() // leave the default for later tests
        attach(app, "theme-settings-sakura-again")
    }

    /// Someone who had picked the dropped Autumn Cat theme lands on Autumn Sakura.
    func testDroppedCatThemeFallsBackToSakura() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugNoScan", "YES", "-theme", "autumnCat"]
        app.launch()
        app.grantPhotosIfNeeded()
        app.tabBars.buttons["Settings"].tap()
        let sakura = app.buttons["settings.theme.autumn"]
        XCTAssertTrue(sakura.waitForExistence(timeout: 5))
        XCTAssertTrue(sakura.isSelected)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
