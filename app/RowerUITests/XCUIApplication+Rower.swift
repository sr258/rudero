import XCTest

extension XCUIApplication {
    /// Launches the app with the Bluetooth permission faked as allowed (`-bluetoothAuth allowed`, S09 C11b):
    /// no `CBCentralManager` is created, so no UI test can bring up (or has to operate) the system
    /// Bluetooth dialog. Every UI test launches through this; the real dialog is a manual device check.
    /// `-uiTestNoAnimations` skips UIKit transitions (S09a Decision 4); `animations: true` opts a test out.
    func launchWithFakeBluetooth(animations: Bool = false) {
        if !animations { launchArguments += ["-uiTestNoAnimations"] }
        launchArguments += ["-bluetoothAuth", "allowed"]
        launch()
    }
}
