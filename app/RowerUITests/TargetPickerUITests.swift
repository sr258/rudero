import XCTest

/// Row with a target → select a preset, then a typed custom distance → Start opens the live screen
/// (UC-06 AC1/AC4, "choose, then Start").
@MainActor
final class TargetPickerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        #endif
    }

    func testCustomDistanceStarts() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "row", "-skipOnboarding", "-inMemoryStore", "-seedRecentTargets"]
        app.launchWithFakeBluetooth()
        let target = app.buttons["Row with a target"]
        XCTAssertTrue(target.waitForExistence(timeout: 15))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: target)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 15), .completed)
        target.tap()
        // Remove from Recent: long press on a recent tile (I-22); only recents have the menu.
        let recent = app.buttons["100 kcal"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.press(forDuration: 1)
        let remove = app.buttons["Remove from Recent"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        // Waits only until the tile is gone (`waitForExistence` would always run out its timeout here).
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: recent)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed)
        // A preset tile only selects; Start starts.
        let preset = app.buttons["500 m"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        for _ in 0..<4 { guard !preset.isHittable else { break }; app.swipeUp() }
        preset.tap()
        XCTAssertTrue(preset.isSelected)
        XCTAssertTrue(app.buttons["picker.start"].isEnabled)
        let field = app.textFields["picker.customValue"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // The pinned Start bar overlays the scroll view: scroll until the field is above it.
        let pinnedStart = app.buttons["picker.start"]
        for _ in 0..<4 { guard field.frame.maxY > pinnedStart.frame.minY else { break }; app.swipeUp() }
        field.tap()
        // Return ends editing, so no keyboard or shortcut bar covers Start (iPad).
        field.typeText("300\n")
        // The custom value replaced the tile selection.
        XCTAssertFalse(preset.isSelected)
        let start = app.buttons["picker.start"]
        XCTAssertTrue(start.isEnabled)
        start.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "live.display").firstMatch
            .waitForExistence(timeout: 15))
    }
}
