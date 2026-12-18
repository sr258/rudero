/// A rower without hardware (UC-04): `DemoRowerSimulation` generates the console's bytes,
/// which go through the real `RowerLink` parser. Nothing is sent anywhere; commands are only
/// recorded like the BLE device does. Runs on `RowerActor` like the BLE rower (NFR-24).
@RowerActor
public final class DemoRower: RowerDevice {
    public private(set) var connection: ConnectionState = .searching
    public private(set) var deviceInfo: DeviceInfo?
    public private(set) var reading: RowerReading?
    public private(set) var lastCommand: [UInt8]?
    public private(set) var frameLog: [FrameLogEntry] = []
    public var desired = DesiredState() {
        didSet {
            guard desired != oldValue else { return }
            if linkUp { sendCommand(at: now()) }
            sync()
        }
    }
    public var onChange: (@RowerActor () -> Void)?

    /// While `true` the simulated rower rests even though the app asked for *running*: the soft
    /// user pause (UC-08 AC1) keeps the console running, a real rower just stops rowing.
    /// Read only by the 1 s tick.
    public var isResting = false

    private let name: String
    private var link = RowerLink()
    private var simulation = DemoRowerSimulation()
    private var task: Task<Void, Never>?
    private var origin = ContinuousClock.now
    private var linkUp = false

    /// `name` is the localized display name, passed in by the app.
    public init(name: String = "Demo rower") {
        self.name = name
    }

    deinit {
        task?.cancel()
    }

    public func start() {
        guard task == nil else { return }
        // Restarting demo mode resets everything, including scenarios.
        link = RowerLink()
        simulation = DemoRowerSimulation()
        origin = .now
        linkUp = false
        connection = .connecting(name: name)
        sync()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.advance(at: self.now())
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        linkUp = false
        connection = .searching
        sync()
    }

    public func select(_ rower: DiscoveredRower) {}
    public func forgetRememberedRower() {}

    public func resetTotals() {
        link.resetTotals()
        sync()
    }

    public func trigger(_ scenario: DemoScenario) {
        simulation.trigger(scenario)
    }

    /// One simulated second at monotonic time `at` (the timer calls this; tests call it directly).
    func advance(at: Duration) {
        let tick = simulation.step(desired: desired, resting: isResting)
        guard tick.linkUp else {
            // Like `BLERower`: a disconnect shows *reconnecting* only after the grace.
            linkUp = false
            connection = link.publishedLiveness(linkUp: false, at: at) == .ok
                ? .connected(name: name) : .reconnecting(name: name)
            sync()
            return
        }
        if !linkUp {
            linkUp = true
            if tick.forgetDevice {
                link.forgetDevice(at: at)
            } else {
                link.resetConnection(at: at)
            }
        }
        for notification in tick.notifications {
            link.receive(notification, at: at)
        }
        sendCommand(at: at)
        connection = link.liveness(at: at) == .ok ? .connected(name: name) : .reconnecting(name: name)
        sync()
    }

    private func now() -> Duration {
        origin.duration(to: .now)
    }

    private func sendCommand(at: Duration) {
        _ = link.nextCommand(for: desired, at: at)
    }

    private func sync() {
        deviceInfo = link.deviceInfo
        reading = link.reading
        lastCommand = link.lastCommand?.bytes
        frameLog = link.frameLog
        onChange?()
    }
}
