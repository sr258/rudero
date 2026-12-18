import XCTest

/// "Target reached" and the cooldown (S09e T4, UC-08 AC8, UC-16 AC1): the tap paths only; texts
/// and rules are unit tests. `-demoCooldown` starts demo mode at "Target reached" of a 100 m target.
@MainActor
final class CooldownUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        #endif
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demoCooldown"]
        app.launchWithFakeBluetooth()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Cool down → the demo rower rows (`cooldown.waiting` becomes `cooldown.active` at the first
    /// stroke) → Finish → the summary has the section.
    func testCoolDownThenFinishShowsSection() {
        let app = launch()
        XCTAssertTrue(element(app, "cooldown.offer").waitForExistence(timeout: 15))
        app.buttons["cooldown.coolDown"].tap()
        XCTAssertTrue(element(app, "cooldown.active").waitForExistence(timeout: 20))
        app.buttons["cooldown.finish"].tap()
        XCTAssertTrue(app.buttons["summary.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "summary.cooldown").waitForExistence(timeout: 5))
    }

    /// Finish at once: the summary has no cooldown section.
    func testFinishWithoutCoolDownHasNoSection() {
        let app = launch()
        XCTAssertTrue(element(app, "cooldown.offer").waitForExistence(timeout: 15))
        app.buttons["cooldown.finish"].tap()
        XCTAssertTrue(app.buttons["summary.done"].waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "summary.cooldown").exists)
    }
}
