import XCTest

/// Drives the app over a large library so the DEBUG "perf" log lines can be read afterwards.
/// Only runs when asked: TEST_RUNNER_MEMORI_PERF=1 xcodebuild … -only-testing:MemoriUITests/PerfProbeTests
final class PerfProbeTests: XCTestCase {
    func testLargeLibraryWalkthrough() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MEMORI_PERF"] == "1", "perf probe only")
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.skipIntro + ["-debugResetData", "YES"]
        app.launch()
        app.grantPhotosIfNeeded(timeout: 120)
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 120))
        sleep(10) // let indexing + scans get going

        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["progress.percent"].waitForExistence(timeout: 30))
        sleep(5)
        app.tabBars.buttons["Memories"].tap()

        app.buttons["mode.random"].tap()
        let keep = app.buttons["keepButton"], delete = app.buttons["deleteButton"]
        XCTAssertTrue(keep.waitForExistence(timeout: 30))
        for i in 0..<30 { (i % 3 == 0 ? delete : keep).tap() }
        app.buttons["deck.back"].tap()
        let later = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Later'")).firstMatch
        if later.waitForExistence(timeout: 10) { later.tap() }

        // Warm relaunch: should come up from the on-disk cache.
        app.terminate()
        app.launchArguments = XCUIApplication.skipIntro
        app.launch()
        XCTAssertTrue(app.buttons["mode.random"].waitForExistence(timeout: 120))
        sleep(5)
    }
}
