import XCTest

final class BackupFlowTests: XCTestCase {
    let folder = "/tmp/memori-backup-uitest"

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugBackupFolder", folder] + extra
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        return app
    }

    private func swiped(_ app: XCUIApplication) -> String {
        app.staticTexts["stat.swiped"].label
    }

    /// A "Nuke Backup" folder from before the rename is renamed to "Memori Backup" when the app goes to the background.
    func testLegacyFolderRenamed() {
        let root = "/tmp/memori-legacy-uitest"
        try? FileManager.default.removeItem(atPath: root)
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugBackupFolder", root + "/Nuke Backup", "-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home) // leaving the app runs the due backup
        let renamed = root + "/Memori Backup"
        let done = expectation(for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: renamed) },
                               evaluatedWith: nil)
        wait(for: [done], timeout: 15)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root + "/Nuke Backup"))
    }

    func testBackupWipeRestore() throws {
        // 1. Fresh progress: keep 3 photos
        var app = launch(["-debugResetData", "YES"])
        XCTAssertEqual(swiped(app), "0")
        app.buttons["mode.random"].tap()
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        for _ in 0..<3 { keep.tap(); usleep(400_000) }
        app.buttons["deck.back"].tap()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 5))
        XCTAssertEqual(swiped(app), "3")

        // 2. Back up from Settings
        app.tabBars.buttons["Settings"].tap()
        let backupNow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back Up Now'")).firstMatch
        app.swipeUp()
        XCTAssertTrue(backupNow.waitForExistence(timeout: 5))
        backupNow.tap()
        sleep(2)
        attach(app, "after-backup")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/Memori-backup.json"))
        // History is in the file too: the 3 kept photos and the one left on top.
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: folder + "/Memori-backup.json"))) as? [String: Any]
        XCTAssertEqual((json?["history"] as? [Any])?.count, 4)
        app.terminate()

        // 3. Wipe
        app = launch(["-debugResetData", "YES"])
        XCTAssertEqual(swiped(app), "0")
        app.terminate()

        // 4. Restore
        app = launch(["-debugRestoreOnLaunch", "YES"])
        let restored = app.staticTexts.matching(NSPredicate(format: "identifier == 'stat.swiped' AND label == '3'")).firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        attach(app, "after-restore")
        app.tabBars.buttons["Memories"].tap()
        app.buttons["home.history"].tap()
        let thumbs = app.descendants(matching: .any).matching(identifier: "history.thumb")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(thumbs.count, 4)
        attach(app, "history-after-restore")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
