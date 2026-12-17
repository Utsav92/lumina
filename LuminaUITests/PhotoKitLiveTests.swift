import XCTest

/// End-to-end against the real PhotoKit repository (no demo data). Destructive to the
/// simulator's photo library, so it only runs when explicitly enabled. See TESTING.md.
@MainActor
final class PhotoKitLiveTests: XCTestCase {
    func testFindAndDeleteExactDuplicateThroughSystemDialog() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LUMINA_LIVE_PHOTOKIT"] == "1", "Set TEST_RUNNER_LUMINA_LIVE_PHOTOKIT=1 and use a disposable simulator")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-appLock", "NO"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let request = app.buttons["Continue"]
        if request.waitForExistence(timeout: 8) {
            request.tap()
            let allow = springboard.buttons["Allow Full Access"].firstMatch
            if allow.waitForExistence(timeout: 10) { allow.tap() }
        }

        app.tabBars.buttons["Clean Up"].tap()
        let exact = app.buttons["cleanup-exact"]
        XCTAssertTrue(exact.waitForExistence(timeout: 15))
        sleep(25)
        exact.tap()
        let keep = app.buttons["keepBest"].firstMatch
        if !keep.waitForExistence(timeout: 20) { app.buttons["Rescan"].tap() }
        XCTAssertTrue(keep.waitForExistence(timeout: 60), "the planted duplicate was not found")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "live-duplicates"; a.lifetime = .keepAlways; add(a)
        keep.tap()
        app.buttons["reviewSelected"].tap()
        app.buttons["deleteSelected"].tap()
        app.buttons["Delete"].firstMatch.tap()
        let system = springboard.buttons["Delete"].firstMatch
        XCTAssertTrue(system.waitForExistence(timeout: 15), "PhotoKit's own confirmation should appear")
        sleep(2) // let the alert finish animating in
        system.tap()
        if !system.waitForNonExistence(timeout: 4) { system.tap() }
        XCTAssertTrue(app.buttons["deleteSelected"].waitForNonExistence(timeout: 20))
    }
}
