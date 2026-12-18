import Foundation

public enum StrapState: Equatable, Sendable {
    /// No strap remembered.
    case none
    case bluetoothOff
    case unauthorized
    case unavailable
    case connecting
    case connected
}

/// A heart rate strap found while scanning.
public struct DiscoveredStrap: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// `nil` for a strap already connected to the system: it does not advertise, so no
    /// signal strength is known.
    public var signal: SignalStrength?

    public init(id: UUID, name: String, signal: SignalStrength?) {
        self.id = id
        self.name = name
        self.signal = signal
    }
}

/// A Bluetooth heart rate strap (UC-03). Runs on `RowerActor` (NFR-24); the UI sees
/// `StrapStatus` snapshots.
@RowerActor public protocol HeartRateSensor: AnyObject, Sendable {
    var state: StrapState { get }
    /// Latest bpm; `nil` when stale or without contact.
    var heartRate: Int? { get }
    /// Identifier of the remembered strap, to mark it in the scan list.
    var rememberedID: UUID? { get }
    var rememberedName: String? { get }
    var discovered: [DiscoveredStrap] { get }
    /// Called after the values above changed.
    var onChange: (@RowerActor () -> Void)? { get set }
    func start()
    func stop()
    func startScan()
    func stopScan()
    func select(_ strap: DiscoveredStrap)
    func forget()
}

extension HeartRateSensor {
    /// The values the UI shows, as one value.
    public var status: StrapStatus {
        StrapStatus(state: state, heartRate: heartRate, rememberedID: rememberedID,
                    rememberedName: rememberedName, discovered: discovered)
    }
}

/// A snapshot of a `HeartRateSensor` for the main actor.
public struct StrapStatus: Equatable, Sendable {
    public var state: StrapState
    public var heartRate: Int?
    public var rememberedID: UUID?
    public var rememberedName: String?
    public var discovered: [DiscoveredStrap]

    public init(state: StrapState = .none, heartRate: Int? = nil, rememberedID: UUID? = nil,
                rememberedName: String? = nil, discovered: [DiscoveredStrap] = []) {
        self.state = state
        self.heartRate = heartRate
        self.rememberedID = rememberedID
        self.rememberedName = rememberedName
        self.discovered = discovered
    }
}

/// Keeps the last strap value for 5 s.
public struct StrapHeartRate: Sendable {
    public static let staleAfter: Duration = .seconds(5)

    private var bpm: Int?
    private var receivedAt: Duration = .zero

    public init() {}

    /// A `nil` bpm (no contact) clears the value.
    public mutating func received(_ bpm: Int?, at: Duration) {
        self.bpm = bpm
        receivedAt = at
    }

    public func value(at: Duration) -> Int? {
        guard let bpm, at - receivedAt < Self.staleAfter else { return nil }
        return bpm
    }
}
