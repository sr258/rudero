import XCTest

final class WeeklyGoalUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        #endif
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyGoal", "off", "-skipOnboarding", "-inMemoryStore", "-tab", "row"]
        app.launchWithFakeBluetooth()
        return app
    }

    /// Short drags in the Settings list until `target` can be tapped. A swipe scrolls the iPad form
    /// sheet so far that the row passes the top and the lazy list drops it.
    private func scroll(_ app: XCUIApplication, to target: XCUIElement) {
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        for _ in 0..<12 where !target.isHittable {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// "Set weekly goal" opens the dialog; Distance, + twice and Done show the ring on Home; the
    /// ring opens the dialog again.
    func testSetGoalFromHome() {
        let app = launch()
        let set = app.buttons["home.weeklyGoal.set"]
        XCTAssertTrue(set.waitForExistence(timeout: 10))
        set.tap()
        let kind = element(app, "goal.kind")
        XCTAssertTrue(kind.waitForExistence(timeout: 10))
        app.buttons["Distance"].firstMatch.tap()
        let plus = app.buttons["goal.plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        plus.tap()
        plus.tap()
        app.buttons["goal.quick.30"].tap()
        let toggle = app.switches["goal.showOnHome"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        toggle.tap()
        app.buttons["goal.done"].tap()
        let ring = element(app, "home.weeklyGoal.ring")
        XCTAssertTrue(ring.waitForExistence(timeout: 10))
        XCTAssertFalse(set.exists)

        ring.tap()
        XCTAssertTrue(element(app, "goal.kind").waitForExistence(timeout: 10))
        app.buttons["goal.done"].tap()
        XCTAssertTrue(ring.waitForExistence(timeout: 10))
    }

    /// The card's "…" menu opens the dialog and hides the card; the Settings overview row → goal page switch
    /// "Show on Home" brings it back (UC-20 AC5).
    func testHideViaMenuAndShowAgainFromSettings() {
        let app = launch()
        let set = app.buttons["home.weeklyGoal.set"]
        XCTAssertTrue(set.waitForExistence(timeout: 10))
        let menu = app.buttons["home.weeklyGoal.menu"]
        menu.tap()
        let open = app.buttons["Weekly goal"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(element(app, "goal.kind").waitForExistence(timeout: 10))
        app.buttons["goal.done"].tap()

        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let hide = app.buttons["Hide from Home"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        XCTAssertTrue(set.waitForNonExistence(timeout: 5))
        XCTAssertFalse(menu.exists)

        app.buttons["Settings"].firstMatch.tap()
        let row = app.buttons["settings.row.weeklyGoal"]
        scroll(app, to: row)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let toggle = app.switches["goal.showOnHome"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        // The switch element spans the row (iPad); tap the switch itself at the end.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let on = NSPredicate(format: "value == '1'")
        wait(for: [XCTNSPredicateExpectation(predicate: on, object: toggle)], timeout: 10)
        XCTAssertEqual(toggle.value as? String, "1")
        // Merged from testGoalFromSettingsRow: Distance, + twice and Done show "22 km" in the row.
        app.buttons["Distance"].firstMatch.tap()
        let plus = app.buttons["goal.plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        plus.tap()
        plus.tap()
        app.buttons["goal.done"].tap()
        XCTAssertTrue(element(app, "goal.kind").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.staticTexts["22 km"].waitForExistence(timeout: 5))
        app.buttons["Done"].firstMatch.tap()
        // A goal is set now: Home shows the goal card (with its menu), not the "set" card.
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertFalse(set.exists)
    }
}
