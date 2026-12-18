import XCTest

final class SummaryUITests: XCTestCase {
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

    /// Rows 12 s (> 10 s, so the workout is kept), ends and confirms. The demo rower is
    /// told to run in *ready*, so its first stroke starts the session (UC-05) and the
    /// Start button can vanish before a tap lands; waiting for Pause covers both paths.
    private func rowAndEnd(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20))
        sleep(12)
        let end = app.buttons["End"]
        XCTAssertTrue(end.waitForExistence(timeout: 10))
        end.tap()
        let confirm = app.alerts.buttons["End"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }

    func testSaveReturnsHome() {
        let app = launch("-inMemoryStore", "-saveDemoSessions", "-demoSession")
        rowAndEnd(app)
        let save = app.buttons["summary.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["summary.title"].exists)
        save.tap()
        XCTAssertTrue(app.buttons["Just row"].waitForExistence(timeout: 10))
        // The saved workout shows up in History (UC-17 AC1).
        app.buttons["History"].firstMatch.tap()
        // The filter is persisted across launches; show all types.
        let filter = app.buttons["history.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        app.buttons["All"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "history.row").firstMatch
            .waitForExistence(timeout: 10))
    }

    func testDiscardAsksForConfirmation() {
        let app = launch("-inMemoryStore", "-recoverDemo")
        let discard = app.buttons["summary.discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 10))
        discard.tap()
        XCTAssertTrue(app.alerts["Discard workout?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["summary.save"].waitForExistence(timeout: 5))
        discard.tap()
        let confirm = app.alerts.buttons["Discard"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["Just row"].waitForExistence(timeout: 10))
    }

    func testDemoSessionShowsNotSavedAndDone() {
        let app = launch("-inMemoryStore", "-demoSession")
        rowAndEnd(app)
        XCTAssertTrue(app.staticTexts["summary.demoBadge"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["summary.save"].exists)
        XCTAssertFalse(app.buttons["summary.discard"].exists)
        app.buttons["summary.done"].tap()
        XCTAssertTrue(app.buttons["Just row"].waitForExistence(timeout: 10))
    }

    func testRecoveredWorkoutCanBeSaved() {
        let app = launch("-inMemoryStore", "-recoverDemo")
        XCTAssertTrue(app.staticTexts["summary.recoveredNote"].waitForExistence(timeout: 10))
        let save = app.buttons["summary.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["Just row"].waitForExistence(timeout: 10))
    }
}
