import XCTest

final class HistoryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        #endif
    }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding"] + arguments
        app.launchWithFakeBluetooth()
        return app
    }

    private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "history.row")
    }

    /// Waits until `predicate` holds for `element` (labels change in place when rows are reused).
    private func wait(_ element: XCUIElement, _ format: String, _ args: Any..., timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, argumentArray: args),
                                                    object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The filter is `@AppStorage` and survives launches; select a type explicitly.
    private func selectFilter(_ title: String, in app: XCUIApplication) {
        let filter = app.buttons["history.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        filter.tap()
        let item = app.buttons[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    func testRowsFilterAndDelete() {
        let app = launch("-inMemoryStore", "-seedWorkouts", "30", "-tab", "history")
        selectFilter("All", in: app)
        let first = rows(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))

        // Filter: one menu tap; the results are unit tested (HistorySectionTests).
        selectFilter("Distance", in: app)
        XCTAssertTrue(wait(first, "label CONTAINS 'Distance'"))

        // Swipe delete: Cancel keeps the row, Delete removes it.
        let oldLabel = first.label
        first.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.alerts["Delete workout?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(wait(first, "label == %@", oldLabel))

        first.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        // F5: the row stays visible until Delete is confirmed.
        XCTAssertEqual(first.label, oldLabel)
        confirm.tap()
        XCTAssertTrue(wait(first, "label != %@", oldLabel))

        // Open the next row, then Back (merged from testOpenRowAndBack).
        first.tap()
        let value = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'summary.value.'")).firstMatch
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        let back = app.navigationBars.buttons["History"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["history.filter"].exists)
    }

    /// The choice between the two empty states is unit tested (HistoryRulesTests); this walks the UI.
    func testFilterWithoutResultsShowsEmptyState() {
        let app = launch("-inMemoryStore", "-tab", "history")
        selectFilter("All", in: app)
        XCTAssertTrue(app.staticTexts["No workouts yet"].waitForExistence(timeout: 10))
        selectFilter("Strokes", in: app)
        XCTAssertTrue(app.staticTexts["No workouts of this type"].waitForExistence(timeout: 5))
    }

    func testDemoExamplesHaveBadgeAndNoDelete() {
        let app = launch("-inMemoryStore", "-demo", "-tab", "history")
        // The filter persists between launches (an earlier test on this clone may have left one).
        selectFilter("All", in: app)
        let first = rows(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.contains("Demo"))
        first.swipeLeft()
        XCTAssertFalse(app.buttons["Delete"].waitForExistence(timeout: 2))
    }

    func testThousandWorkoutsScroll() throws {
        #if os(iOS)
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Performance check runs on iPad only")
        #endif
        let app = launch("-inMemoryStore", "-seedWorkouts", "1000", "-tab", "history")
        XCTAssertTrue(rows(app).firstMatch.waitForExistence(timeout: 60))
        for _ in 0..<10 { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(rows(app).firstMatch.exists)
    }
}
