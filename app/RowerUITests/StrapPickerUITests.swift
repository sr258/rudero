import XCTest

/// Settings → Heart rate strap opens the page, which scans and shows the searching row (UC-03 AC1,
/// UC-32 AC3). Bluetooth is faked (no central), so no straps are found.
final class StrapPickerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    func testStrapPageShowsSearching() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-tab", "row", "-health", "unavailable"]
        app.launchWithFakeBluetooth()

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let row = app.buttons["settings.row.strap"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()

        // No strap remembered and no straps in the simulator: the page only searches.
        XCTAssertTrue(app.navigationBars["Heart rate strap"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Searching for heart rate sensors…"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Forget Strap"].exists)
    }
}
