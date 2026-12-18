import XCTest

/// Onboarding flow (UC-21 AC3): shown on first launch, completed once, skippable.
@MainActor
final class OnboardingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        // The selected tab is `@SceneStorage` and survives relaunches: a History test that ran
        // before on the same simulator clone would otherwise leave Home hidden after onboarding.
        app.launchArguments = arguments + ["-tab", "row"]
        app.launchWithFakeBluetooth()
        return app
    }

    func testSkipOnWelcomeGoesHome() {
        let app = launch("-inMemoryStore", "-resetOnboarding", "-health", "unavailable")
        let skip = app.buttons["onboarding.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        // Onboarding replaces Home from the first frame (K10): no tabs behind it.
        XCTAssertFalse(app.buttons["Settings"].firstMatch.exists)
        XCTAssertFalse(app.buttons["home.intervals"].exists)
        skip.tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)
    }

    /// Bluetooth "Later" → profile Skip → Apple Health → "Not now" → Home → "Allow Bluetooth" (UC-21 AC3).
    func testLaterThenSkipThenHealthNotNowGoesHome() {
        let app = launch("-inMemoryStore", "-resetOnboarding", "-health", "off")
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        let later = app.buttons["onboarding.bluetoothLater"]
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()
        // Done and Skip are the last section of the scrolling form (I-15).
        let skip = app.buttons["onboarding.profileSkip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        for _ in 0..<4 where !skip.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(skip.isHittable)
        skip.tap()
        let notNow = app.buttons["onboarding.healthNotNow"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 5))
        notNow.tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.healthNotNow"].exists)
        // "Later" kept Bluetooth off; Home offers it, and the tap starts it.
        let allow = app.buttons["home.allowBluetooth"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        allow.tap()
        XCTAssertTrue(allow.waitForNonExistence(timeout: 5))
    }

    /// Welcome → Continue → Bluetooth step (own screen, "Allow Bluetooth") → profile: type a year, a weight
    /// and read the privacy policy → Done → Health → Home (UC-21 AC3, NFR-25).
    func testWelcomeBluetoothProfileDoneGoesHome() {
        let app = launch("-inMemoryStore", "-resetOnboarding", "-health", "off")
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["onboarding.skip"].exists)
        next.tap()

        let allow = app.buttons["onboarding.bluetoothAllow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["profile.birthYear"].exists)
        allow.tap()

        let year = app.textFields["profile.birthYear"]
        XCTAssertTrue(year.waitForExistence(timeout: 15))
        year.tap()
        year.typeText("2006")
        let weight = app.textFields["profile.weight"]
        XCTAssertTrue(weight.isHittable)
        weight.tap()
        weight.typeText("70")
        XCTAssertEqual(app.textFields["profile.weight"].value as? String, "70")
        XCTAssertEqual(app.textFields["profile.birthYear"].value as? String, "2006")

        // Onboarding has no "Close keyboard" button (Done sits above the number pad): scrolling the form
        // closes the number pad.
        let privacy = app.buttons["profile.privacy"]
        for _ in 0..<3 where !privacy.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.tap()
        // On iPad the first tap can only end the editing session (the keyboard stays up): tap again.
        let back = app.navigationBars.buttons.firstMatch
        if !back.waitForExistence(timeout: 3) { privacy.tap() }
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()

        let done = app.buttons["onboarding.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        for _ in 0..<4 where !done.isHittable { app.collectionViews.firstMatch.swipeUp() }
        done.tap()
        let save = app.buttons["onboarding.healthSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)
    }
}
