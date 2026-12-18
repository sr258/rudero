import XCTest

/// Debug backup (S09 C6), tap path: `-developerRoute backup` → Back up all data… → result row → system save dialog (opens by itself).
/// The restore file picker is a system UI outside the app; round trip, validation and "nothing
/// changes on error" are unit tests in `BackupTests`.
final class BackupUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    func testSaveBackupOpensDialog() {
        let app = XCUIApplication()
        app.launchArguments = ["-inMemoryStore", "-skipOnboarding", "-seedWorkouts", "5", "-tab", "row",
                               "-health", "unavailable", "-developerRoute", "backup"]
        app.launchWithFakeBluetooth()

        let export = app.buttons["backup.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        export.tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'rower-backup-'")).firstMatch
        let save = app.buttons["backup.save"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(save.waitForExistence(timeout: 5))

        // I-25: the export must bring up the system save dialog. It is a remote view, so the
        // check is that it covers the app's own button.
        // The dialog opens by itself after the export (one step).
        var covered = false
        for _ in 0..<20 where !covered {
            covered = !save.isHittable
            if !covered { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertTrue(covered, "The save dialog did not appear after the export")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }

        // Restore is enabled (no session); its file picker runs out of process and is not
        // reachable from XCUITest, so the path stops here.
        let restore = app.buttons["backup.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        XCTAssertTrue(restore.isEnabled)
    }
}
