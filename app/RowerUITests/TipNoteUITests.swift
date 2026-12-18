import XCTest

/// The one-time tip note (UC-25 AC3): "-tipNote" shows it on Home at launch.
final class TipNoteUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-tipNote", "-tipStore", "fake"]
        app.launchWithFakeBluetooth()
        return app
    }

    func testSupportOpensSettingsOnTipPage() {
        let app = launch()
        let support = app.alerts.buttons["Support the App"]
        XCTAssertTrue(support.waitForExistence(timeout: 10))
        support.tap()
        XCTAssertTrue(app.buttons["support.tip.small"].waitForExistence(timeout: 10))
    }

    func testNotNowDismisses() {
        let app = launch()
        let notNow = app.alerts.buttons["Not Now"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 10))
        notNow.tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
