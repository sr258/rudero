import Foundation
import RowerKit

/// Everything `DeviceManager` shows, as one value (NFR-24).
struct DeviceHubState: Equatable, Sendable {
    var device = RowerDeviceState()
    var strap = StrapStatus()
    var rememberedRowerName: String?
}

/// The devices on `RowerActor` (NFR-24): the BLE rower, the demo rower while demo mode is on,
/// and the heart rate strap. `DeviceManager` drives it from the main actor; `SessionRunner`
/// reads the active device and the strap directly, on the same actor.
@RowerActor
final class DeviceHub {
    let ble: BLERower
    let strap: any HeartRateSensor
    private(set) var demo: DemoRower?
    /// The active device: the demo rower while demo mode is on, else the BLE rower.
    var device: any RowerDevice { demo ?? ble }
    /// The session's update; called once after a burst of device or strap changes.
    var onChange: (@RowerActor () -> Void)?

    private var publisher: Throttle?
    private var changeScheduled = false
    /// What the session engine reads; only a change of these runs the session.
    private struct SessionInputs: Equatable {
        var reading: RowerReading?
        var connection: ConnectionState
        var deviceInfo: DeviceInfo?
        var heartRate: Int?
    }
    private var lastInputs: SessionInputs?

    nonisolated init(ble: BLERower, strap: any HeartRateSensor) {
        self.ble = ble
        self.strap = strap
    }

    /// Connects the devices and publishes their state through `deliver`, at most every 100 ms.
    func connect(deliver: @escaping @Sendable (DeviceHubState) -> Void) {
        let publisher = Throttle { [weak self] in
            guard let self else { return }
            deliver(self.state)
        }
        self.publisher = publisher
        ble.onChange = { [weak self] in self?.changed() }
        strap.onChange = { [weak self] in self?.changed() }
        publisher.flush()
    }

    var state: DeviceHubState {
        DeviceHubState(device: device.state, strap: strap.status, rememberedRowerName: ble.rememberedRowerName)
    }

    /// Publishes the current state now (tests, `DeviceManager.settled()`).
    func publishNow() {
        publisher?.flush()
    }

    func startDemo(name: String, start: Bool) {
        guard demo == nil else { return }
        ble.stop()
        let demo = DemoRower(name: name)
        demo.onChange = { [weak self] in self?.changed() }
        self.demo = demo
        if start { demo.start() }
        changed()
    }

    func endDemo(startBLE: Bool) {
        guard let demo else { return }
        demo.stop()
        demo.onChange = nil
        self.demo = nil
        if startBLE { ble.start() }
        changed()
    }

    /// Device and strap callbacks can come in bursts (one per notification); the session runs
    /// once per burst, after the callback returned, and only when its inputs changed, like the
    /// observation of reading, connection, device info and heart rate it replaces.
    private func changed() {
        publisher?.trigger()
        let device = device
        let inputs = SessionInputs(reading: device.reading, connection: device.connection,
                                   deviceInfo: device.deviceInfo, heartRate: strap.heartRate)
        guard inputs != lastInputs else { return }
        lastInputs = inputs
        guard !changeScheduled else { return }
        changeScheduled = true
        Task { [weak self] in
            guard let self else { return }
            self.changeScheduled = false
            self.onChange?()
        }
    }
}

extension UserDefaults {
    /// The suite `name`, or `.standard` for `nil`. `UserDefaults` is not `Sendable`, so types on
    /// `RowerActor` get a suite name and open their own instance of the same domain.
    static func suite(_ name: String?) -> UserDefaults {
        name.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }
}
