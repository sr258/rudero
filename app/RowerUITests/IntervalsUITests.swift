import XCTest

/// Interval library (UC-10 AC2) and program selection (UC-11) in demo mode.
@MainActor
final class IntervalsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demo", "-tab", "row"]
        // `-tab row`: the selected tab survives relaunches (`@SceneStorage`); a History test on
        // the same simulator clone would otherwise leave this launch on History.
        // The argument domain overrides remembered program values from earlier runs.
        app.launchArguments += ["-program.minutes", "15", "-program.peak", "12"]
        app.launchWithFakeBluetooth()
        return app
    }

    private func row(_ app: XCUIApplication, startingWith name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// New with work by distance and an own level → Edit changes the repetitions → a preset's
    /// Duplicate opens the editor on "<structure> copy" → tapping a preset starts it.
    func testCreateDuplicateDeleteEditPresetAndStart() {
        let app = launch()
        let intervals = app.buttons["home.intervals"]
        XCTAssertTrue(intervals.waitForExistence(timeout: 10))
        intervals.tap()

        // Part 1 (was testCreateDuplicateAndDeleteInterval): New → save → listed under "My intervals" →
        // Duplicate opens the editor, Cancel keeps the copy → Delete asks for confirmation.
        XCTAssertTrue(app.buttons["intervals.new"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["My intervals"].exists)
        // The explanation is shown on top also when no own intervals exist (K8).
        XCTAssertTrue(app.staticTexts["intervals.explanation"].exists)
        app.buttons["intervals.new"].tap()
        let name = app.textFields["intervals.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test")
        app.buttons["intervals.save"].tap()

        XCTAssertTrue(app.staticTexts["My intervals"].waitForExistence(timeout: 5))
        let original = row(app, startingWith: "Test,")
        XCTAssertTrue(original.waitForExistence(timeout: 5))

        original.swipeLeft()
        app.buttons["Duplicate"].tap()
        XCTAssertTrue(app.textFields["intervals.name"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["intervals.name"].value as? String, "Test copy")
        app.buttons["Cancel"].tap()
        let copy = row(app, startingWith: "Test copy")
        XCTAssertTrue(copy.waitForExistence(timeout: 5))

        copy.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(original.exists)

        // Part 2: the library is back to the presets and "Test".
        XCTAssertTrue(app.buttons["intervals.new"].waitForExistence(timeout: 5))
        app.buttons["intervals.new"].tap()
        XCTAssertTrue(app.textFields["intervals.name"].waitForExistence(timeout: 5))
        app.buttons["Distance"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["500 m"].waitForExistence(timeout: 5))
        let ownLevel = app.switches["Own level"].firstMatch
        ownLevel.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.steppers["Level 12"].waitForExistence(timeout: 5))
        app.buttons["intervals.save"].tap()

        let saved = row(app, startingWith: "8 × 500 m / 1:00")
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(saved.label.contains("Levels 12 / –"), saved.label)
        saved.swipeLeft()
        app.buttons["Edit"].tap()
        let repetitions = app.steppers["Repetitions 8"]
        XCTAssertTrue(repetitions.waitForExistence(timeout: 5))
        repetitions.buttons.element(boundBy: 1).tap()
        app.buttons["intervals.save"].tap()
        XCTAssertTrue(row(app, startingWith: "9 × 500 m / 1:00").waitForExistence(timeout: 5))

        let preset = row(app, startingWith: "10 × 0:30 / 0:30")
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.swipeLeft()
        app.buttons["Duplicate"].tap()
        XCTAssertTrue(app.textFields["intervals.name"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["intervals.name"].value as? String, "10 × 0:30 / 0:30 copy")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(row(app, startingWith: "10 × 0:30 / 0:30 copy").waitForExistence(timeout: 5))

        row(app, startingWith: "8 × 1:00 / 1:00").tap()
        XCTAssertTrue(app.buttons["live.display"].waitForExistence(timeout: 15))
    }

    /// Programs → first program: a changed duration is discarded by Back → changed again and
    /// Start opens the live screen (the shared last-used value saved on Start is unit tested in
    /// `ProgramMemoryTests`).
    func testStartProgram() {
        let app = launch()
        let programs = app.buttons["home.programs"]
        XCTAssertTrue(programs.waitForExistence(timeout: 10))
        programs.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "programs.row")
        let first = rows.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.buttons["programs.start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.steppers["Highest level 12"].exists)
        let duration = app.steppers["Duration 15 min"]
        XCTAssertTrue(duration.exists)
        duration.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.steppers["Duration 16 min"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("15 min"), "Back discards the change: \(first.label)")
        first.tap()
        XCTAssertTrue(app.steppers["Duration 15 min"].waitForExistence(timeout: 5))
        app.steppers["Duration 15 min"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.steppers["Duration 16 min"].waitForExistence(timeout: 5))
        app.buttons["programs.start"].tap()
        XCTAssertTrue(app.buttons["live.display"].waitForExistence(timeout: 15))
    }
}
