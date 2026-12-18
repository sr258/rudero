/// What the simulated console did during one second.
public struct DemoTick: Equatable, Sendable {
    /// `false` while the simulated link is down.
    public var linkUp: Bool
    /// Notifications of this second, in order (may be empty, split or merged).
    public var notifications: [[UInt8]]
    /// On the first tick after a reconnect: the device should forget its device info
    /// (`manualRower`, `missingDeviceInfo`) instead of only resetting the connection.
    public var forgetDevice: Bool

    public init(linkUp: Bool, notifications: [[UInt8]], forgetDevice: Bool = false) {
        self.linkUp = linkUp
        self.notifications = notifications
        self.forgetDevice = forgetDevice
    }
}

/// Deterministic simulation of the rower console, one `step` per second. It produces the
/// bytes a real console would send, so the demo exercises the real parser (NFR-17).
public struct DemoRowerSimulation: Sendable {
    private static let strokeRatePattern = [24, 25, 26, 25, 24, 23, 22, 23]
    private static let garbage: [UInt8] = [0x01, 0x13, 0x07, 0x99, 0xAA]

    // Rowing state (internal, never reset by console counter resets)
    private var distance = 0.0       // m
    private var calories = 0.0       // kcal
    private var strokes = 0.0
    private var runningSeconds = 0
    private var level = 9
    private var running = false
    private var strokeRate = 0
    // Offsets of the console counters (counter reset)
    private var distanceBase = 0.0
    private var caloriesBase = 0.0
    private var strokesBase = 0.0

    private var tickIndex = 0
    private var isManual = false
    private var sendsDeviceInfo = true
    private var forgetOnReconnect = false

    // Scenario state
    private var silentTicks = 0
    private var downTicks = 0
    private var reconnectPending = false
    /// Device info is sent once after a reconnect, even while running.
    private var infoPending = false
    private var heartRateLossTicks = 0
    private var malformedPending = false
    private var splitRemaining = 0
    private var mergedRemaining = 0
    private var levelChangePending = false
    private var pendingByte9: UInt8?

    public init() {}

    /// Speed in m/s for `level` (2:30 per 500 m at level 1, about 2:00 at level 24).
    public static func speed(level: Int) -> Double {
        3.33 + 0.0365 * Double(level - 1)
    }

    public mutating func trigger(_ scenario: DemoScenario) {
        switch scenario {
        case .connectionLoss: silentTicks = 9
        case .disconnectAndReconnect: disconnect()
        case .counterReset: resetConsoleCounters()
        case .heartRateLoss: heartRateLossTicks = 15
        case .malformedFrames: malformedPending = true
        case .splitFrames: splitRemaining = 5
        case .mergedFrames: mergedRemaining = 5
        case .levelChangedAtConsole: levelChangePending = true
        case .consoleStart: pendingByte9 = 0x81
        case .consolePause: pendingByte9 = 0x82
        case .manualRower:
            disconnect()
            isManual = true
            forgetOnReconnect = true
        case .missingDeviceInfo:
            disconnect()
            sendsDeviceInfo = false
            forgetOnReconnect = true
        }
    }

    /// Simulates one second with the state the app asked for. `resting` makes *running* behave
    /// like *paused* (nobody rows during the app's soft user pause).
    public mutating func step(desired: DesiredState, resting: Bool = false) -> DemoTick {
        tickIndex += 1
        advanceRowing(desired: desired, resting: resting)

        if downTicks > 0 {
            downTicks -= 1
            return DemoTick(linkUp: false, notifications: [])
        }
        var forget = false
        if reconnectPending {
            reconnectPending = false
            resetConsoleCounters()
            infoPending = true
            forget = forgetOnReconnect
            forgetOnReconnect = false
        }
        if silentTicks > 0 {
            silentTicks -= 1
            return DemoTick(linkUp: true, notifications: [], forgetDevice: forget)
        }
        return DemoTick(linkUp: true, notifications: notifications(), forgetDevice: forget)
    }

    // MARK: - Rowing

    private mutating func disconnect() {
        downTicks = 4
        reconnectPending = true
    }

    private mutating func resetConsoleCounters() {
        distanceBase = distance
        caloriesBase = calories
        strokesBase = strokes
    }

    private mutating func advanceRowing(desired: DesiredState, resting: Bool) {
        level = min(max(desired.level, 1), 24)
        switch desired.runState {
        case .stopped:
            running = false
            strokeRate = 0
            distance = 0; calories = 0; strokes = 0; runningSeconds = 0
            distanceBase = 0; caloriesBase = 0; strokesBase = 0
        case .paused:
            running = false
            strokeRate = 0
        case .running where resting:
            running = false
            strokeRate = 0
        case .running:
            running = true
            strokeRate = Self.strokeRatePattern[runningSeconds % Self.strokeRatePattern.count]
            runningSeconds += 1
            distance += Self.speed(level: level)
            calories += 0.2 * Double(level) / 9
            strokes += Double(strokeRate) / 60
        }
    }

    private var gripHeartRate: UInt8 {
        if heartRateLossTicks > 0 || runningSeconds == 0 { return 0 }
        return UInt8(95 + 45 * min(runningSeconds, 180) / 180)
    }

    // MARK: - Bytes

    private mutating func notifications() -> [[UInt8]] {
        var result: [[UInt8]] = []
        if malformedPending {
            malformedPending = false
            var bad = statusFrame(rateVariant: true)
            bad[11] = bad[11] &+ 1
            result.append(Self.garbage + bad)
        }

        let rateVariant = tickIndex % 2 == 1
        let status = statusFrame(rateVariant: rateVariant)
        if heartRateLossTicks > 0 { heartRateLossTicks -= 1 }
        levelChangePending = false
        pendingByte9 = nil
        let info = sendsDeviceInfo && (!running || infoPending) ? deviceInfoFrame() : nil
        infoPending = false

        if mergedRemaining > 0 {
            mergedRemaining -= 1
            // Status + device info, or (while running, no info) both status variants.
            result.append(status + (info ?? statusFrame(rateVariant: !rateVariant)))
        } else if splitRemaining > 0 {
            splitRemaining -= 1
            let offset = 1 + (splitRemaining * 4 + 3) % 11   // 1...11, varies per frame
            result.append(Array(status[..<offset]))
            result.append(Array(status[offset...]))
            if let info { result.append(info) }
        } else {
            result.append(status)
            if let info { result.append(info) }
        }
        return result
    }

    private func statusFrame(rateVariant: Bool) -> [UInt8] {
        let first = rateVariant ? strokeRate : Int(strokes - strokesBase)
        var byte9: UInt8 = 0
        var byte10: UInt8 = 0
        if levelChangePending {
            byte9 = 0xC1
            byte10 = UInt8(min(level + 3, 24))
        } else if let pendingByte9 {
            byte9 = pendingByte9
        }
        var frame: [UInt8] = [0x20, rateVariant ? 0x30 : 0x20]
        frame += Self.bcd(first)
        frame += Self.bcd(Int((distance - distanceBase) / 10))
        frame += Self.bcd(Int(calories - caloriesBase))
        frame += [gripHeartRate, byte9, byte10]
        frame.append(Checksum.compute(frame))
        return frame
    }

    private func deviceInfoFrame() -> [UInt8] {
        var frame: [UInt8] = [0x40, 0x04, isManual ? 0x56 : 0x52, 0x18, 0x01, 0x01, 0x01, 0x00]
        frame.append(Checksum.compute(frame))
        return frame
    }

    /// Four decimal digits as two BCD bytes (values above 9999 wrap).
    private static func bcd(_ value: Int) -> [UInt8] {
        let v = max(value, 0) % 10000
        return [UInt8((v / 1000) << 4 | (v / 100) % 10), UInt8(((v / 10) % 10) << 4 | v % 10)]
    }
}
