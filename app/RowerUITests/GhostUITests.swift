import XCTest

@MainActor
final class GhostUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        #endif
    }

    private func waitUntil(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 15) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    // The tests end on the live screen: the demo rower starts the session on its first stroke,
    // so whether Cancel or End is shown depends on timing; leaving Live is covered elsewhere.

    /// Row with a target, opponent Steady pace, a 500 m preset, Start: the live screen shows the lane.
    func testRaceFixedPace() {
        let app = openPicker(opponent: "Steady pace")
        // Pace menu: open the minutes menu, choose a value, the picker stays open.
        let minutes = app.buttons["Minutes"].firstMatch
        XCTAssertTrue(minutes.waitForExistence(timeout: 5))
        minutes.tap()
        let three = app.buttons["3 min"].firstMatch
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        three.tap()
        let distance = app.segmentedControls.buttons["Distance"]
        XCTAssertTrue(distance.waitForExistence(timeout: 5))
        distance.tap()
        let preset = app.buttons["500 m"].firstMatch
        for _ in 0..<4 { guard !preset.isHittable else { break }; app.swipeUp() }
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        let start = app.buttons["picker.start"]
        XCTAssertTrue(start.isEnabled)
        start.tap()
        XCTAssertTrue(lane(app).waitForExistence(timeout: 15))
    }

    /// Row with a target, opponent Personal best: tap a best, then Start starts the race (I-29).
    /// Selection and the enabled rule are `TargetPickerRulesTests`.
    func testRacePersonalBestChooseThenStart() {
        let app = openPicker(opponent: "Personal best")
        let best = app.descendants(matching: .any).matching(identifier: "picker.reference").firstMatch
        XCTAssertTrue(best.waitForExistence(timeout: 5))
        best.tap()
        app.buttons["picker.start"].tap()
        XCTAssertTrue(lane(app).waitForExistence(timeout: 15))
    }

    /// History (demo examples) → a workout that qualifies → "Race this workout" starts the race.
    func testRaceThisWorkoutFromDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "history", "-skipOnboarding", "-inMemoryStore"]
        app.launchWithFakeBluetooth()
        // In the toolbar overflow menu the item has no identifier, only its label.
        let race = app.buttons["Race this workout"]
        // The filter is stored in the defaults; choose Distance explicitly, so the first row is
        // the newest distance workout (the 2,000 m example).
        let filter = app.buttons["history.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 15))
        filter.tap()
        let distance = app.buttons["Distance"].firstMatch
        XCTAssertTrue(distance.waitForExistence(timeout: 5))
        distance.tap()
        let row = app.descendants(matching: .any).matching(identifier: "history.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        // On a narrow screen the toolbar folds the button into its overflow menu.
        if !race.waitForExistence(timeout: 5) {
            let overflow = app.buttons["TopOverflowBarButtonItem"]
            XCTAssertTrue(overflow.waitForExistence(timeout: 5))
            overflow.tap()
        }
        XCTAssertTrue(race.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(race, "isEnabled == true"))
        race.tap()
        XCTAssertTrue(lane(app).waitForExistence(timeout: 15))
    }

    private func lane(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "live.ghostLane").firstMatch
    }

    /// Demo Home → "Row with a target" → the given opponent.
    private func openPicker(opponent title: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "row", "-skipOnboarding", "-inMemoryStore"]
        app.launchWithFakeBluetooth()
        let target = app.buttons["Row with a target"]
        XCTAssertTrue(target.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(target, "isEnabled == true"))
        target.tap()
        let opponent = app.descendants(matching: .any).matching(identifier: "picker.opponent").firstMatch
        XCTAssertTrue(opponent.waitForExistence(timeout: 10))
        // Wide sheets show the opponents as segments; narrow ones as a menu that opens first.
        let option = app.buttons[title].firstMatch
        if !option.exists { opponent.tap() }
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        return app
    }
}
