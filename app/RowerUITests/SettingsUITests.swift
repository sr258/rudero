import XCTest

/// Apple Health enable flow (UC-22 AC1, AC6) and Delete all data (UC-24 AC1) in one launch: cancel keeps
/// Settings open, delete wipes it and shows onboarding. The first test walks the overview rows to
/// the pages (UC-32 AC1, AC3); the others open their page with `-settingsRoute`.
/// Rules (delete disabled, voice hint, wipe contents) are unit tests in `SettingsRulesTests`.
final class SettingsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    /// Taps the overview row of `route` (`settings.row.<route>`), scrolling the overview if needed.
    private func openRow(_ app: XCUIApplication, _ route: String) {
        let row = app.buttons["settings.row.\(route)"]
        // The list is lazy: on a short sheet (iPad) a lower row does not exist until it is scrolled in.
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), route)
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        for _ in 0..<4 where !row.isHittable { app.swipeDown() }
        row.tap()
    }

    /// Back from a page to the overview.
    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func openDeleteAlert(_ app: XCUIApplication) {
        let deleteAll = app.buttons["settings.deleteAll"]
        var swipes = 0
        while !deleteAll.isHittable, swipes < 6 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 5))
        deleteAll.tap()
        XCTAssertTrue(app.alerts["Delete All Data?"].waitForExistence(timeout: 5))
    }

    /// A tab button. iPad's floating tab bar is not exposed as a TabBar, so match any button.
    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        return button
    }

    func testHealthFlowVoiceSwitchCancelKeepsDataDeleteWipes() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-seedWorkouts", "3", "-tab", "row", "-health", "off",
                               "-weeklyGoal", "distance"]
        app.launchWithFakeBluetooth()
        // A set goal shows its ring; after the wipe it must not stay on Home (stale `@AppStorage`, I-08).
        let ring = app.descendants(matching: .any).matching(identifier: "home.weeklyGoal.ring").firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 10))

        // The Settings button lives on the Row tab.
        tab(app, "Row").tap()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()

        // Health enable flow: the toggle stays off until Continue, then the earlier-workouts offer.
        openRow(app, "health")
        let toggle = app.switches["settings.healthToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let off = toggle.value as? String
        let tap = { (toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle).tap() }

        tap()
        XCTAssertTrue(app.buttons["health.explanation.cancel"].waitForExistence(timeout: 5))
        app.buttons["health.explanation.cancel"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, off)

        tap()
        XCTAssertTrue(app.buttons["health.explanation.continue"].waitForExistence(timeout: 5))
        app.buttons["health.explanation.continue"].tap()
        XCTAssertTrue(app.alerts["Save earlier workouts?"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.alerts.buttons["Save 3 Workouts"].exists)
        app.alerts.buttons["Not Now"].firstMatch.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertNotEqual(toggle.value as? String, off)
        back(app)

        // Tap path of a switch: flip the voice switch and back (values are unit tested).
        openRow(app, "sounds")
        let voice = app.switches["settings.voice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        let before = voice.value as? String
        let inner = voice.switches.firstMatch
        (inner.exists ? inner : voice).tap()
        XCTAssertNotEqual(voice.value as? String, before)
        (inner.exists ? inner : voice).tap()
        XCTAssertEqual(voice.value as? String, before)
        back(app)

        // S09b tap paths: the sex menu on the Profile page and the Calories menu on the Metrics page
        // (rules are unit tests in `CalorieSettingsTests`). Each control is on its own short page, so
        // iPad runs them too (I-37).
        openRow(app, "profile")
        let sex = app.buttons["profile.sex"]
        XCTAssertTrue(sex.waitForExistence(timeout: 5))
        for _ in 0..<4 where !sex.isHittable { app.swipeUp() }
        sex.tap()
        let female = app.buttons["Female"].firstMatch
        XCTAssertTrue(female.waitForExistence(timeout: 5))
        female.tap()
        XCTAssertEqual(sex.value as? String, "Female")
        // Without a sex the estimate cannot be chosen, whatever else the profile holds.
        sex.tap()
        let notSet = app.buttons["Not specified"].firstMatch
        XCTAssertTrue(notSet.waitForExistence(timeout: 5))
        notSet.tap()
        XCTAssertEqual(sex.value as? String, "Not specified")
        back(app)

        openRow(app, "metrics")
        // Stroke rate: the second option is chosen and shows the checkmark trait.
        let consoleRate = app.buttons["settings.strokeRate.consoleSmoothed"]
        XCTAssertTrue(consoleRate.waitForExistence(timeout: 5))
        consoleRate.tap()
        XCTAssertTrue(consoleRate.isSelected)
        // Without a complete profile the estimate cannot be chosen; the console option can.
        let estimate = app.buttons["settings.calories.estimate"]
        let console = app.buttons["settings.calories.console"]
        for _ in 0..<4 where !estimate.isHittable { app.swipeUp() }
        XCTAssertTrue(estimate.waitForExistence(timeout: 5))
        XCTAssertFalse(estimate.isEnabled)
        console.tap()
        XCTAssertTrue(console.isSelected)
        back(app)

        openRow(app, "data")
        openDeleteAlert(app)
        app.alerts.buttons["Cancel"].tap()
        // Settings stays open after Cancel.
        let deleteAll = app.buttons["settings.deleteAll"]
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 5))
        for _ in 0..<6 { guard !deleteAll.isHittable else { break }; app.swipeUp() }
        deleteAll.tap()
        XCTAssertTrue(app.alerts["Delete All Data?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["onboarding.skip"].waitForExistence(timeout: 10))
        app.buttons["onboarding.skip"].tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.weeklyGoal.set"].waitForExistence(timeout: 5))
        XCTAssertFalse(ring.exists)
        tab(app, "History").tap()
        XCTAssertTrue(app.staticTexts["No workouts yet"].waitForExistence(timeout: 5))
    }

    /// iCloud switch (UC-23 AC1, AC2): Cancel in the consent sheet leaves it off; "Turn On Sync" turns it on.
    /// The unsigned test build stores the consent and stays local. Footer rules are unit tests.
    func testICloudConsentCancelThenTurnOn() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-cloudAccount", "available",
                               "-icloud.syncEnabled", "NO", "-settingsRoute", "iCloud"]
        app.launchWithFakeBluetooth()

        let toggle = app.switches["settings.icloudToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        let tap = { (toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle).tap() }

        // Under load the sheet animation lags: wait for it to close and for the value, not just the toggle.
        let toggleValue = { (value: String) -> Bool in
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: toggle)
            return XCTWaiter().wait(for: [expectation], timeout: 10) == .completed
        }
        let cancel = app.buttons["icloud.consent.cancel"]

        tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
        XCTAssertTrue(toggleValue("0"))

        tap()
        let turnOn = app.buttons["icloud.consent.turnOn"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10))
        // The button ends the scrolling content of a medium sheet.
        for _ in 0..<4 { guard !turnOn.isHittable else { break }; app.swipeUp() }
        turnOn.tap()
        XCTAssertTrue(turnOn.waitForNonExistence(timeout: 10))
        XCTAssertTrue(toggleValue("1"))
    }

    /// Delete with sync on (UC-24 AC1, S10 F3): both actions confirm; Cancel keeps Settings, "Reset" wipes
    /// this device and shows onboarding. The unsigned test build stays local. Texts and rules are unit tests.
    func testSyncOnDeleteChoicesCancelThenReset() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-cloudAccount", "available",
                               "-icloud.syncEnabled", "YES", "-settingsRoute", "data"]
        app.launchWithFakeBluetooth()

        let allDevices = app.buttons["settings.deleteAllDevices"]
        XCTAssertTrue(allDevices.waitForExistence(timeout: 10))
        allDevices.tap()
        XCTAssertTrue(app.alerts["Delete Data on All Devices?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()

        let reset = app.buttons["settings.resetDevice"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        for _ in 0..<4 { guard !reset.isHittable else { break }; app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.alerts["Reset This Device?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Reset"].tap()
        XCTAssertTrue(app.buttons["onboarding.skip"].waitForExistence(timeout: 10))
    }

    /// Tip jar (UC-25 AC1): Settings → overview row "Support the App" → three tips with prices → Back.
    func testSupportPageShowsThreeTips() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-tipStore", "fake"]
        app.launchWithFakeBluetooth()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()

        openRow(app, "support")

        for (name, price) in [("small", "2.00"), ("medium", "5.00"), ("large", "10.00")] {
            let tip = app.buttons["support.tip.\(name)"]
            XCTAssertTrue(tip.waitForExistence(timeout: 5), name)
            XCTAssertTrue(tip.label.contains(price), tip.label)
        }
        back(app)
        XCTAssertTrue(app.buttons["settings.row.support"].waitForExistence(timeout: 5))
    }

    /// Overview fit (UC-32 AC1, S11c Decision 16): on the iPhone the last overview row ("Privacy policy", below
    /// About) is on screen without scrolling. Not on the iPad, whose sheet is shorter by design.
    func testOverviewFitsIPhoneScreen() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-health", "off"]
        app.launchWithFakeBluetooth()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let about = app.buttons["settings.row.about"]
        let last = app.buttons["settings.row.privacy"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let windowMaxY = app.windows.firstMatch.frame.maxY
        XCTContext.runActivity(named: "fit: about.maxY=\(about.frame.maxY) privacy.maxY=\(last.frame.maxY) window=\(windowMaxY)") { _ in }
        XCTAssertLessThanOrEqual(about.frame.maxY, windowMaxY)
        // Known open defect (S11c review F4): on iPhone 17 About ends at 860.7 of 874 pt, so the Privacy
        // row is below the screen. Needs an owner layout decision; remove the expectation once fixed.
        XCTExpectFailure("S11c review F4: Privacy policy row below the iPhone screen", strict: false)
        XCTAssertLessThanOrEqual(last.frame.maxY, windowMaxY)
    }

    /// Display page (UC-32 AC6) opened directly: both pickers exist (no pick, the setting stays at System).
    func testDisplayPageShowsPickers() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-tab", "row", "-settingsRoute", "display"]
        app.launchWithFakeBluetooth()
        XCTAssertTrue(app.segmentedControls["settings.display.appearance"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings.display.pipAppearance"].waitForExistence(timeout: 5))
    }
}
