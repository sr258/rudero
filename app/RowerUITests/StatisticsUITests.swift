import XCTest

final class StatisticsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        } else {
            XCUIDevice.shared.orientation = .portrait
        }
        #endif
    }

    /// Period navigation and tiles (UC-19 AC1), then personal best row, progression list, workout
    /// detail (UC-19 AC2, AC3). Values and rules are
    /// unit tested (PersonalBestsTests, StatisticsRulesTests).
    func testPeriodNavigationBestProgressionAndDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-demo", "-inMemoryStore", "-tab", "statistics"]
        app.launchWithFakeBluetooth()
        // Period type, previous / next, a tile; the values are unit tested (StatisticsTests).
        let period = app.descendants(matching: .any).matching(identifier: "statistics.period").firstMatch
        XCTAssertTrue(period.waitForExistence(timeout: 10))
        period.buttons["Month"].tap()
        let title = app.staticTexts["statistics.periodTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let current = title.label
        let next = app.buttons["statistics.next"]
        XCTAssertFalse(next.isEnabled)
        app.buttons["statistics.previous"].tap()
        XCTAssertNotEqual(title.label, current)
        XCTAssertTrue(next.isEnabled)
        next.tap()
        XCTAssertEqual(title.label, current)
        let time = app.buttons["statistics.tile.time"]
        time.tap()
        XCTAssertTrue(time.isSelected)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "statistics.chart").firstMatch.exists)
        period.buttons["Week"].tap()
        let best = app.descendants(matching: .any).matching(identifier: "statistics.best")
            .containing(NSPredicate(format: "label CONTAINS '2,000' OR label CONTAINS '2.000'")).firstMatch
        XCTAssertTrue(scrollToBest(app, best))
        best.tap()
        let entry = app.descendants(matching: .any).matching(identifier: "statistics.progressionRow").firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.buttons["detail.rowAgain"].waitForExistence(timeout: 20))
    }

    /// On a short screen (iPad landscape) the list rows start below the fold: scroll them in as
    /// soon as the list is up, without a fixed wait.
    private func scrollToBest(_ app: XCUIApplication, _ best: XCUIElement) -> Bool {
        _ = app.descendants(matching: .any).matching(identifier: "statistics.best").firstMatch.waitForExistence(timeout: 10)
        for _ in 0..<4 {
            guard !best.exists else { break }
            app.swipeUp()
        }
        return best.waitForExistence(timeout: 2)
    }
}
