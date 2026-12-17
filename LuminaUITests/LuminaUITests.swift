import XCTest

@MainActor
final class LuminaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-LuminaUITest", "-gridColumns", "3"] + extra
        app.launch()
    }
    private func tab(_ name: String) {
        let b = app.tabBars.buttons[name]
        XCTAssertTrue(b.waitForExistence(timeout: 10))
        b.tap()
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    func testOnboarding() {
        launch(["-LuminaOnboarding"])
        XCTAssertTrue(app.staticTexts["Your memories, intelligently organized."].waitForExistence(timeout: 10))
        shot("01-onboarding")
        let next = app.buttons["onboardingNext"]
        for title in ["Quietly intelligent", "Private by design", "Photo access", "First look"] {
            next.tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), title)
        }
        next.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
    }

    func testNavigationBetweenAllSections() {
        launch()
        for name in ["Library", "Discover", "Clean Up", "Settings", "Home"] {
            tab(name)
            XCTAssertTrue(app.tabBars.buttons[name].isSelected, name)
        }
    }

    func testNavigationStateIsKept() {
        launch()
        tab("Discover")
        app.buttons["Smart Albums"].tap()
        XCTAssertTrue(app.navigationBars["Smart Albums"].waitForExistence(timeout: 5))
        tab("Library"); tab("Discover")
        XCTAssertTrue(app.navigationBars["Smart Albums"].waitForExistence(timeout: 5))
    }

    func testPhotoSelection() {
        launch()
        tab("Library")
        app.buttons["selectButton"].tap()
        let cell = app.descendants(matching: .any).matching(identifier: "photoCell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        cell.tap()
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
    }

    func testViewerOpensAndCloses() {
        launch()
        tab("Library")
        shot("03-library")
        app.descendants(matching: .any).matching(identifier: "photoCell").firstMatch.tap()
        XCTAssertTrue(app.buttons["closeViewer"].waitForExistence(timeout: 5))
        app.buttons["closeViewer"].tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
    }

    func testSearch() {
        launch()
        tab("Home")
        sleep(12) // let the demo library finish OCR
        let field = app.textFields["searchField"].firstMatch
        field.tap()
        field.typeText("coffee\n")
        XCTAssertTrue(app.staticTexts["1 result"].waitForExistence(timeout: 20))
        shot("04-search")
    }

    func testFiltering() {
        launch()
        tab("Library")
        app.buttons["filterMenu"].tap()
        app.buttons["Favorites only"].tap()
        let cells = app.descendants(matching: .any).matching(identifier: "photoCell")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(cells.allElementsBoundByIndex.allSatisfy { $0.label.contains("favorite") })
    }

    func testSmartAlbumCreation() {
        launch()
        tab("Discover")
        app.buttons["Smart Albums"].tap()
        app.buttons["newAlbumButton"].tap()
        let name = app.textFields["albumNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Green things")
        app.buttons["saveAlbumButton"].tap()
        XCTAssertTrue(app.staticTexts["Green things"].waitForExistence(timeout: 5))
    }

    func testCleanupReviewRequiresConfirmation() {
        launch()
        sleep(15) // let analysis hash the demo library
        tab("Clean Up")
        shot("06-cleanup")
        app.buttons["cleanup-exact"].tap()
        let keep = app.buttons["keepBest"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 30))
        shot("07-duplicates")
        keep.tap()
        app.buttons["reviewSelected"].tap()
        let delete = app.buttons["deleteSelected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        shot("08-review")
        delete.tap()
        // Nothing is deleted until the confirmation dialog's own button is pressed.
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 15))
    }

    func testSettings() {
        launch()
        tab("Settings")
        XCTAssertTrue(app.staticTexts["Automatic classification"].waitForExistence(timeout: 5) || app.switches["Automatic classification"].exists)
        shot("09-settings")
    }

    func testDiscover() {
        launch()
        sleep(10)
        tab("Discover")
        shot("05-discover")
        app.buttons["Lumina AI"].tap()
        XCTAssertTrue(app.navigationBars["Lumina AI"].waitForExistence(timeout: 5))
        shot("10-assistant")
    }

    func testAccessibilityAudit() throws {
        launch()
        tab("Clean Up")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        tab("Settings")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    }
}
