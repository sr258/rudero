import Foundation

/// Connection state of a rower device, shown on the home screen (UC-01 AC3).
/// Demo mode is not a connection state; the app knows when it uses the demo device.
public enum ConnectionState: Equatable, Sendable {
    case bluetoothOff
    case unauthorized
    case unavailable
    case searching
    /// Several rowers found (or the remembered one is missing); the user chooses (UC-01 AC2).
    case choosing([DiscoveredRower])
    case connecting(name: String)
    case connected(name: String)
    /// Link lost or silent; the device reconnects automatically (UC-02).
    case reconnecting(name: String)
    /// The last console found was another Cardiofit machine (bike, treadmill …); it was
    /// disconnected and the search continues (UC-01 AC4).
    case unsupported(CardiofitMachine)

    /// The state shown: while the device only searches, the last unsupported machine stays
    /// visible; every other state (Bluetooth off, choosing, connecting …) wins (S11 Decision 5).
    public static func published(base: ConnectionState, lastUnsupported: CardiofitMachine?) -> ConnectionState {
        if base == .searching, let lastUnsupported { return .unsupported(lastUnsupported) }
        return base
    }
}

/// A rower found while scanning.
public struct DiscoveredRower: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var signal: SignalStrength

    public init(id: UUID, name: String, signal: SignalStrength) {
        self.id = id
        self.name = name
        self.signal = signal
    }
}

public enum SignalStrength: Equatable, Sendable {
    case strong, medium, weak

    /// RSSI in dBm: >= -60 strong, >= -80 medium, otherwise weak.
    /// CoreBluetooth reports 127 when the RSSI is not available; that counts as weak.
    public init(rssi: Int) {
        switch rssi {
        case 127: self = .weak
        case (-60)...: self = .strong
        case (-80)...: self = .medium
        default: self = .weak
        }
    }
}

/// What the app wants the console to do. Sent at least once per second while connected.
public struct DesiredState: Equatable, Sendable {
    /// Idle state is `.paused` (owner decision, S02 Decision 15).
    public var runState: RunState
    /// Requested level; clamped to the device's level range when sent.
    public var level: Int

    public init(runState: RunState = .paused, level: Int = 9) {
        self.runState = runState
        self.level = level
    }
}

/// One entry of the debug frame log.
public struct FrameLogEntry: Identifiable, Equatable, Sendable {
    public enum Direction: Equatable, Sendable {
        case received, sent
    }

    /// Sequence number, unique per `RowerLink`.
    public var id: Int
    /// Monotonic time since the device was started.
    public var at: Duration
    public var direction: Direction
    public var bytes: [UInt8]
    /// Developer text (not localized).
    public var summary: String

    public init(id: Int, at: Duration, direction: Direction, bytes: [UInt8], summary: String) {
        self.id = id
        self.at = at
        self.direction = direction
        self.bytes = bytes
        self.summary = summary
    }

    /// Bytes as uppercase hex separated by spaces, e.g. `20 02 09 00 2B`.
    public var hex: String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
