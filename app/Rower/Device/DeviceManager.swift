import CoreBluetooth
import Observation
import RowerKit
import SwiftUI

/// Owns the BLE rower and, while demo mode is on, the demo rower (S02 Decision 24).
/// `device` is the active one; the scene phase only starts or stops the active device, so
/// the rower's Bluetooth stays off while demo mode is on (UC-04 AC4). Demo mode is not persisted.
/// The heart rate strap follows the scene phase like the rower, also in demo mode
/// (S05 Decision 10).
///
/// NFR-24: the devices live in `DeviceHub` on `RowerActor`. This main-actor object keeps the
/// lifecycle flags, sends commands in order through `actorTasks`, and shows snapshots of the
/// devices (`device`, `strap`) published at most every 100 ms.
@MainActor @Observable
final class DeviceManager {
    /// The active device's values (demo or BLE). An object with one property per value, so a
    /// view that reads the connection is not redrawn for every frame in the debug log.
    let device = DeviceStatus()
    private(set) var strap = StrapStatus()
    /// Name of the remembered real rower, `nil` when none is remembered.
    private(set) var rememberedRowerName: String?
    private(set) var isDemo = false
    /// True from the start of a session until Done, Cancel or discard (S03 Decision 23a);
    /// set by `SessionController`. Demo mode cannot be switched while it is set. While it is
    /// set, going to the background does not stop the device (NFR-20); when it is cleared in
    /// the background, the device is stopped then.
    var sessionActive = false {
        didSet {
            if oldValue, !sessionActive, isInBackground {
                run { hub in
                    hub.device.stop()
                    hub.strap.stop()
                }
            }
        }
    }

    /// Bluetooth devices start only after "Allow Bluetooth" in onboarding or on Home, or at the end of
    /// an onboarding without "Later" (UC-21 AC3, S05 Decision 11). Gates the BLE rower and the strap;
    /// the demo rower is never gated.
    var bluetoothAllowed: Bool {
        didSet {
            guard oldValue != bluetoothAllowed, isActive else { return }
            let allowed = bluetoothAllowed, isDemo = isDemo
            run { hub in
                if allowed {
                    if !isDemo { hub.ble.start() }
                    hub.strap.start()
                } else {
                    hub.ble.stop()
                    hub.strap.stop()
                }
            }
        }
    }

    /// The devices; only touched on `RowerActor`.
    @ObservationIgnored let hub: DeviceHub
    /// Operations on `RowerActor` in the order they were sent; `SessionController` uses the same
    /// queue, so "start demo" and "begin" arrive in the order they were tapped.
    @ObservationIgnored let actorTasks = OrderedTasks()
    /// Snapshots and events for the main actor, in order.
    @ObservationIgnored let mainTasks = OrderedTasks()
    @ObservationIgnored private var isActive = false
    /// The last scene phase was `.background`.
    @ObservationIgnored private var isInBackground = false

    init(ble: BLERower = BLERower(), strap: any HeartRateSensor = BLEHeartRateStrap(),
         bluetoothAllowed: Bool = OnboardingRules.startsBluetooth(defaults: .standard)) {
        self.bluetoothAllowed = bluetoothAllowed
        let hub = DeviceHub(ble: ble, strap: strap)
        self.hub = hub
        let mainTasks = mainTasks
        actorTasks.send { @RowerActor [weak self] in
            hub.connect { state in
                mainTasks.send { @MainActor in self?.apply(state) }
            }
        }
    }

    #if DEBUG
    /// UI tests (`-bluetoothAuth allowed|denied`): the permission the user "gave". The rower and the strap
    /// never create a `CBCentralManager`, so no system Bluetooth dialog appears (S09 C11b).
    @ObservationIgnored private(set) var fakeAuthorization: CBManagerAuthorization?

    convenience init(fakeAuthorization: CBManagerAuthorization, defaultsSuite: String? = nil,
                     bluetoothAllowed: Bool = OnboardingRules.startsBluetooth(defaults: .standard)) {
        let state: CBManagerState = fakeAuthorization == .allowedAlways ? .poweredOn : .unauthorized
        self.init(ble: BLERower(defaultsSuite: defaultsSuite, fakeCentralState: state),
                  strap: BLEHeartRateStrap(defaultsSuite: defaultsSuite, fake: true),
                  bluetoothAllowed: bluetoothAllowed)
        self.fakeAuthorization = fakeAuthorization
    }
    #endif

    /// The system Bluetooth permission is not answered yet (the dialog is still to come or up).
    var isBluetoothAuthorizationUndetermined: Bool {
        #if DEBUG
        if let fakeAuthorization { return fakeAuthorization == .notDetermined }
        #endif
        return CBManager.authorization == .notDetermined
    }

    /// Runs `operation` on `RowerActor` after everything sent before.
    func run(_ operation: @escaping @RowerActor @Sendable (DeviceHub) -> Void) {
        let hub = hub
        actorTasks.send { @RowerActor in operation(hub) }
    }

    /// Returns when every command sent so far ran and its result is shown (tests).
    func settled() async {
        let mainTasks = mainTasks
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            run { hub in
                hub.publishNow()
                mainTasks.send { done.resume() }
            }
        }
    }

    private func apply(_ state: DeviceHubState) {
        device.apply(state.device)
        if strap != state.strap { strap = state.strap }
        if rememberedRowerName != state.rememberedRowerName { rememberedRowerName = state.rememberedRowerName }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isActive = true
            isInBackground = false
            let startDevice = isDemo || bluetoothAllowed, startStrap = bluetoothAllowed
            run { hub in
                if startDevice { hub.device.start() }
                if startStrap { hub.strap.start() }
            }
        case .background:
            isActive = false
            isInBackground = true
            // A session keeps recording and controlling the rower in the background (NFR-20).
            if !sessionActive {
                run { hub in
                    hub.device.stop()
                    hub.strap.stop()
                }
            }
        default:
            break
        }
    }

    func startDemo() {
        guard !isDemo, !sessionActive else { return }
        isDemo = true
        let name = String(localized: "Demo rower", comment: "Name of the simulated rower in demo mode")
        let start = isActive
        run { $0.startDemo(name: name, start: start) }
    }

    func endDemo() {
        guard isDemo, !sessionActive else { return }
        isDemo = false
        let startBLE = isActive && bluetoothAllowed
        run { $0.endDemo(startBLE: startBLE) }
    }

    /// Triggers a demo scenario; does nothing outside demo mode.
    func trigger(_ scenario: DemoScenario) {
        run { $0.demo?.trigger(scenario) }
    }

    /// Connects to a rower chosen from the list (UC-01 AC2).
    func select(_ rower: DiscoveredRower) {
        run { $0.device.select(rower) }
    }

    /// Debug screen: sets the run state and level sent to the console.
    func setDesired(_ desired: DesiredState) {
        run { $0.device.desired = desired }
    }

    /// Debug screen: sets the accumulated totals to 0.
    func resetTotals() {
        run { $0.device.resetTotals() }
    }

    func forgetRememberedRower() {
        run { $0.ble.forgetRememberedRower() }
    }

    /// Forgets the remembered rower and strap (Delete all data, S05 Decision 20).
    func forgetAllDevices() {
        run { hub in
            hub.ble.forgetRememberedRower()
            hub.strap.forget()
        }
    }

    // MARK: - Strap (UC-03)

    func startStrapScan() { run { $0.strap.startScan() } }
    func stopStrapScan() { run { $0.strap.stopScan() } }
    func selectStrap(_ strap: DiscoveredStrap) { run { $0.strap.select(strap) } }
    func forgetStrap() { run { $0.strap.forget() } }
}

/// The active device's values on the main actor (NFR-24), set from `RowerDeviceState`
/// snapshots; each property changes only when its value does.
@MainActor @Observable
final class DeviceStatus {
    private(set) var connection: ConnectionState = .searching
    private(set) var deviceInfo: DeviceInfo?
    private(set) var reading: RowerReading?
    private(set) var desired = DesiredState()
    private(set) var lastCommand: [UInt8]?
    private(set) var frameLog: [FrameLogEntry] = []

    /// Device info, or the fallback (metric, motorised, levels 1-24) when none has arrived.
    var effectiveInfo: DeviceInfo { deviceInfo ?? .fallback }

    /// All values as one snapshot (debug screen).
    var state: RowerDeviceState {
        RowerDeviceState(connection: connection, deviceInfo: deviceInfo, reading: reading, desired: desired,
                         lastCommand: lastCommand, frameLog: frameLog)
    }

    func apply(_ state: RowerDeviceState) {
        if connection != state.connection { connection = state.connection }
        if deviceInfo != state.deviceInfo { deviceInfo = state.deviceInfo }
        if reading != state.reading { reading = state.reading }
        if desired != state.desired { desired = state.desired }
        if lastCommand != state.lastCommand { lastCommand = state.lastCommand }
        if frameLog != state.frameLog { frameLog = state.frameLog }
    }
}
