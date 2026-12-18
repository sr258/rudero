import Foundation
import Testing
import SwiftUI
@testable import Rower

/// Bluetooth start after the welcome screen (UC-21 AC3, S05 Decision 11). Runs in demo mode so
/// the real BLE rower is never started.
@MainActor
struct DeviceManagerTests {
    private func makeManager(allowed: Bool, strap: FakeHeartRateSensor) -> DeviceManager {
        let suite = "DeviceManagerTests.\(UUID().uuidString)"
        UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
        let manager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: strap, bluetoothAllowed: allowed)
        manager.startDemo()
        return manager
    }

    @Test func strapDoesNotStartUntilBluetoothIsAllowed() async {
        let strap = FakeHeartRateSensor()
        let manager = makeManager(allowed: false, strap: strap)
        manager.scenePhaseChanged(.active)
        await manager.settled()
        #expect(await strap.startCount == 0)

        manager.bluetoothAllowed = true
        await manager.settled()
        #expect(await strap.startCount == 1)

        manager.bluetoothAllowed = false
        await manager.settled()
        #expect(await strap.stopCount == 1)
    }

    @Test func strapStartsOnActiveWhenAllowed() async {
        let strap = FakeHeartRateSensor()
        let manager = makeManager(allowed: true, strap: strap)
        manager.scenePhaseChanged(.active)
        await manager.settled()
        #expect(await strap.startCount == 1)
    }

    @Test func allowingBeforeActiveStartsNothingYet() async {
        let strap = FakeHeartRateSensor()
        let manager = makeManager(allowed: false, strap: strap)
        manager.bluetoothAllowed = true
        await manager.settled()
        #expect(await strap.startCount == 0)
        manager.scenePhaseChanged(.active)
        await manager.settled()
        #expect(await strap.startCount == 1)
    }

    /// `-bluetoothAuth` (S09 C11b): parsed values, and the faked permission without a real central.
    @Test func fakeBluetoothAuthorizationArgument() {
        #expect(LaunchOptions.fakeBluetoothAuthorization("allowed") == .allowedAlways)
        #expect(LaunchOptions.fakeBluetoothAuthorization("denied") == .denied)
        #expect(LaunchOptions.fakeBluetoothAuthorization("maybe") == nil)
        #expect(LaunchOptions.fakeBluetoothAuthorization(nil) == nil)
    }

    /// `-uiTestNoAnimations` (S09a Decision 4): present or absent.
    @Test func uiTestNoAnimationsArgument() {
        #expect(LaunchOptions.uiTestNoAnimations(arguments: ["Rower", "-tab", "row", "-uiTestNoAnimations"]))
        #expect(!LaunchOptions.uiTestNoAnimations(arguments: ["Rower", "-tab", "row"]))
        #expect(!LaunchOptions.uiTestNoAnimations(arguments: []))
    }

    /// `-cycleTabs <tab>,<tab>,<n>` (S09c Decision 8): known tabs and a positive round count.
    @Test func cycleTabsArgument() {
        #expect(LaunchOptions.cycleTabs("statistics,history,5")
            == LaunchOptions.CycleTabs(tabs: [.statistics, .history], rounds: 5))
        #expect(LaunchOptions.cycleTabs("row,2") == LaunchOptions.CycleTabs(tabs: [.row], rounds: 2))
        #expect(LaunchOptions.cycleTabs("statistics,history") == nil)
        #expect(LaunchOptions.cycleTabs("statistics,settings,3") == nil)
        #expect(LaunchOptions.cycleTabs("history,0") == nil)
        #expect(LaunchOptions.cycleTabs("5") == nil)
        #expect(LaunchOptions.cycleTabs(nil) == nil)
    }

    @Test func fakeBluetoothAllowedSearchesWithoutDialog() async {
        let suite = "DeviceManagerTests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
        let manager = DeviceManager(fakeAuthorization: .allowedAlways, defaultsSuite: suite, bluetoothAllowed: true)
        #expect(!manager.isBluetoothAuthorizationUndetermined)
        manager.scenePhaseChanged(.active)
        await manager.settled()
        #expect(manager.device.connection == .searching)
        manager.scenePhaseChanged(.background)
    }

    @Test func fakeBluetoothDeniedShowsUnauthorized() async {
        let suite = "DeviceManagerTests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
        let manager = DeviceManager(fakeAuthorization: .denied, defaultsSuite: suite, bluetoothAllowed: true)
        #expect(!manager.isBluetoothAuthorizationUndetermined)
        manager.scenePhaseChanged(.active)
        await manager.settled()
        #expect(manager.device.connection == .unauthorized)
        manager.scenePhaseChanged(.background)
    }
}
