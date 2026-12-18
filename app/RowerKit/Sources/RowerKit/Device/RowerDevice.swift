/// A rowing machine the app talks to: the BLE rower or the demo rower (NFR-17).
/// Implementations use `RowerLink` for parsing, accumulation, echo bits and the frame log.
/// They run on `RowerActor` (NFR-24); the UI sees `RowerDeviceState` snapshots.
@RowerActor public protocol RowerDevice: AnyObject, Sendable {
    var connection: ConnectionState { get }
    /// Device info from the console; `nil` until received (use `effectiveInfo`).
    var deviceInfo: DeviceInfo? { get }
    var reading: RowerReading? { get }
    /// Run state and level; sent at least once per second and immediately on change.
    var desired: DesiredState { get set }
    /// Bytes of the last command sent.
    var lastCommand: [UInt8]? { get }
    /// Last 200 frames (received and sent), newest first. Debug only.
    var frameLog: [FrameLogEntry] { get }
    /// Called after the values above changed.
    var onChange: (@RowerActor () -> Void)? { get set }

    func start()
    func stop()
    /// Connects to a rower chosen from the list (UC-01 AC2).
    func select(_ rower: DiscoveredRower)
    func forgetRememberedRower()
    /// Sets the accumulated totals to 0 (debug screen); counting continues from the console values.
    func resetTotals()
}

extension RowerDevice {
    /// Device info, or the fallback (metric, motorised, levels 1-24) when none has arrived.
    public var effectiveInfo: DeviceInfo { deviceInfo ?? .fallback }

    /// The values the UI shows, as one value.
    public var state: RowerDeviceState {
        RowerDeviceState(connection: connection, deviceInfo: deviceInfo, reading: reading, desired: desired,
                         lastCommand: lastCommand, frameLog: frameLog)
    }
}

/// A snapshot of a `RowerDevice` for the main actor.
public struct RowerDeviceState: Equatable, Sendable {
    public var connection: ConnectionState
    public var deviceInfo: DeviceInfo?
    public var reading: RowerReading?
    public var desired: DesiredState
    public var lastCommand: [UInt8]?
    public var frameLog: [FrameLogEntry]

    public init(connection: ConnectionState = .searching, deviceInfo: DeviceInfo? = nil,
                reading: RowerReading? = nil, desired: DesiredState = DesiredState(),
                lastCommand: [UInt8]? = nil, frameLog: [FrameLogEntry] = []) {
        self.connection = connection
        self.deviceInfo = deviceInfo
        self.reading = reading
        self.desired = desired
        self.lastCommand = lastCommand
        self.frameLog = frameLog
    }

    /// Device info, or the fallback (metric, motorised, levels 1-24) when none has arrived.
    public var effectiveInfo: DeviceInfo { deviceInfo ?? .fallback }
}
