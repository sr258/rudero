import XCTest

final class DetailUITests: XCTestCase {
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

    private func firstRow(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "history.row").firstMatch
    }

    private func waitFor(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The history filter persists between launches; the first row must be any workout with samples.
    private func openFirstWorkout(_ app: XCUIApplication) {
        let filter = app.buttons["history.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        filter.tap()
        let all = app.buttons["All"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
    }

    /// Axis tap selects the segment; Delete asks first (UC-18 AC1, AC3). Persistence of the axis
    /// and the row-again rule are unit tests (HistoryRulesTests).
    func testAxisTapAndDelete() {
        let app = launch("-inMemoryStore", "-seedWorkouts", "30", "-tab", "history")
        openFirstWorkout(app)
        let distance = app.segmentedControls["detail.axis"].buttons["Distance"]
        XCTAssertTrue(distance.waitForExistence(timeout: 20))
        distance.tap()
        XCTAssertTrue(waitFor(distance, "isSelected == true"))
        app.segmentedControls["detail.axis"].buttons["Time"].tap()
        let delete = app.buttons["detail.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(app.alerts["Delete workout?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let confirm = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["history.filter"].waitForExistence(timeout: 10))
    }

    /// Interval example in demo history: Row again starts the same plan (UC-10 AC5); Delete is absent in demo. The phase
    /// table instead of splits is a unit test (HistoryRulesTests).
    func testIntervalWorkoutShowsPhaseTableAndRowsAgain() {
        let app = launch("-inMemoryStore", "-demo", "-tab", "history")
        let filter = app.buttons["history.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        filter.tap()
        let intervals = app.buttons["Intervals"].firstMatch
        XCTAssertTrue(intervals.waitForExistence(timeout: 5))
        intervals.tap()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let rowAgain = app.buttons["detail.rowAgain"]
        XCTAssertTrue(waitFor(rowAgain, "isEnabled == true", timeout: 20))
        XCTAssertFalse(app.buttons["detail.delete"].exists)
        rowAgain.tap()
        XCTAssertTrue(app.descendants(matching: .any)["live.interval"].firstMatch.waitForExistence(timeout: 20))
    }

    /// The work-phase table fits a 320 pt wide detail (UC-26, compact layout); screenshot kept for
    /// the review of column fit.
    func testIntervalTableFitsCompactWidth() {
        let app = launch("-galleryState", "detail.intervalsCompact320")
        XCTAssertTrue(app.staticTexts["Pace"].firstMatch.waitForExistence(timeout: 10))
        // The last column header of the table; the detail is centred in a 320 pt frame.
        let hr = app.staticTexts["HR"].firstMatch
        let window = app.windows.firstMatch.frame
        for _ in 0..<10 where !(hr.exists && hr.frame.maxY < window.maxY - 100) { app.swipeUp() }
        XCTAssertTrue(hr.exists)
        XCTAssertLessThanOrEqual(hr.frame.maxX, window.midX + 160)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "detail.intervalsCompact320"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Export → CSV of a demo example opens the share sheet, which closes again (UC-30 AC1, AC2).
    /// File name and contents are unit tests (WorkoutExportTests). Not via `-galleryState`: with the
    /// menu open over the gallery standalone state the app never reports idle (2 × 60 s stalls).
    func testExportCSVOpensShareSheet() {
        let app = launch("-inMemoryStore", "-demo", "-tab", "history")
        openFirstWorkout(app)
        let export = app.buttons["detail.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        export.tap()
        let csv = app.buttons["detail.export.csv"]
        XCTAssertTrue(csv.waitForExistence(timeout: 5))
        csv.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "share-sheet"
        shot.lifetime = .keepAlways
        add(shot)
        let close = app.buttons.matching(NSPredicate(format: "identifier IN {'Close', 'header.closeButton'} OR label IN {'Close', 'Cancel'}")).firstMatch
        if close.waitForExistence(timeout: 3) {
            close.tap()
        } else {
            app.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(waitFor(sheet, "exists == false"))
        XCTAssertTrue(export.isHittable)
    }
}
