import XCTest

@MainActor
final class LiveUITests: XCTestCase {
    private let metrics = ["time", "distance", "pace", "strokeRate", "strokes", "calories", "heartRate"]

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func row(_ app: XCUIApplication, _ group: String, _ metric: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "display.\(group).\(metric)").firstMatch
    }

    /// The metric whose row in the picker `group` is selected (nil when none reports it).
    private func selected(_ app: XCUIApplication, _ group: String) -> String? {
        metrics.first { row(app, group, $0).exists && row(app, group, $0).isSelected }
    }

    /// UC-08 AC1: Pause shows "Paused – row to continue" (the demo rests), Resume brings Pause back.
    /// UC-09 AC2 / UC-26 AC2: the Display sheet survives the live refresh, takes a new main value
    /// without closing, on iPhone a metric already in use cannot be chosen, and Done closes it.
    func testPauseResumeAndDisplaySheetStaysOpen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demoSession"]
        app.launchWithFakeBluetooth()

        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        pause.tap()
        XCTAssertTrue(app.staticTexts["Paused – row to continue"].waitForExistence(timeout: 5))
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.exists)
        resume.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))

        let display = app.buttons["live.display"]
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        display.tap()
        let sheet = app.navigationBars["Display"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        // The one wait that is the behaviour: the sheet must survive a few live refreshes.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(sheet.exists)

        let hero = try XCTUnwrap(selected(app, "hero"))

        // Compact layout only (iPad shows everything at once): the slot pickers are below the fold
        // of the half-height sheet; a metric already in use cannot be chosen.
        if UIDevice.current.userInterfaceIdiom != .pad {
            let slotRow = row(app, "0", hero)
            let list = app.collectionViews.firstMatch
            for _ in 0..<8 where !(slotRow.exists && slotRow.isHittable) { list.swipeUp() }
            XCTAssertTrue(slotRow.waitForExistence(timeout: 5))
            XCTAssertFalse(slotRow.isSelected)
            slotRow.tap()
            XCTAssertFalse(slotRow.isSelected)
            XCTAssertTrue(sheet.exists)
            for _ in 0..<8 where !row(app, "hero", hero).isHittable { list.swipeDown() }
            XCTAssertEqual(selected(app, "hero"), hero)
        }

        let other = try XCTUnwrap(metrics.first { $0 != hero && row(app, "hero", $0).isHittable })
        row(app, "hero", other).tap()
        XCTAssertTrue(row(app, "hero", other).isSelected)
        XCTAssertTrue(sheet.exists)

        sheet.buttons["Done"].tap()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet)
        wait(for: [closed], timeout: 5)
        XCTAssertTrue(display.isHittable)
    }

    /// NFR-07 / NFR-23 (S09 C9): in iPhone landscape the rails layout offers Pause, Resume, level and
    /// End, all hittable without scrolling; End asks and leaves the live screen.
    func testLandscapeRailsPauseResumeEnd() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demoSession"]
        app.launchWithFakeBluetooth()

        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        XCTAssertTrue(pause.isHittable)
        XCTAssertTrue(app.buttons["live.display"].isHittable)
        XCTAssertTrue(app.buttons["Increase level"].isHittable)
        XCTAssertTrue(app.buttons["Decrease level"].isHittable)
        pause.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))

        let end = app.buttons["End"]
        XCTAssertTrue(end.isHittable)
        end.tap()
        let confirm = app.alerts.buttons["End"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["Pause"])
        wait(for: [gone], timeout: 10)
    }

    /// UC-10 AC3 (S06 Decision 30): `-demoIntervals` opens the live screen with the interval
    /// progress; Start keeps it and the phase runs.
    func testDemoIntervalsShowIntervalProgress() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demoIntervals", "0"]
        app.launchWithFakeBluetooth()

        let progress = app.descendants(matching: .any).matching(identifier: "live.interval").firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 15))
        // The demo rows in *ready*; its first stroke can start the session before the tap lands, so
        // Start becomes Pause (same place) and the tap pauses; Resume then reaches the same state.
        // A coordinate tap on the main button, because an element tap fails when Start is gone; the
        // frame is read again while the button is being replaced (no element, infinite frame).
        let main = app.buttons.matching(NSPredicate(format: "label IN {'Start', 'Pause'}")).firstMatch
        XCTAssertTrue(main.waitForExistence(timeout: 10))
        var frame = main.frame
        for _ in 0..<10 where !frame.minX.isFinite { frame = main.frame }
        XCTAssertTrue(frame.minX.isFinite)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        let resume = app.buttons["Resume"]
        if resume.waitForExistence(timeout: 2) { resume.tap() }
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(progress.exists)
    }

    /// UC-11 AC4 (S06 Decision 30): `-demoProgram` opens the live screen with the program profile.
    func testDemoProgramShowsProgramProgress() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-inMemoryStore", "-demoProgram", "0"]
        app.launchWithFakeBluetooth()

        let progress = app.descendants(matching: .any).matching(identifier: "live.program").firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 15))
        // The type label shows as the title once *ready* ends (compact: no room next to the phase text).
        let title = app.descendants(matching: .any).matching(identifier: "live.title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15))

        // UC-07 AC5: Rising tide starts at level 1 at offset 0, so − is at its bound.
        let down = app.buttons["Decrease level"]
        let up = app.buttons["Increase level"]
        XCTAssertTrue(down.waitForExistence(timeout: 5))
        XCTAssertFalse(down.isEnabled)
        XCTAssertTrue(up.isEnabled)
        up.tap()
        XCTAssertTrue(down.waitForEnabled(timeout: 3))
        down.tap()
        XCTAssertTrue(down.waitForDisabled(timeout: 3))
    }
}

private extension XCUIElement {
    func waitForEnabled(_ enabled: Bool = true, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled)), object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    func waitForDisabled(timeout: TimeInterval) -> Bool { waitForEnabled(false, timeout: timeout) }
}
