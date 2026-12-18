/// Shared, pure core of every `RowerDevice`: turns received bytes into device info, the
/// merged reading and accumulated totals, builds the commands (level clamp, echo bits),
/// keeps the debug frame log and tracks liveness for the watchdog.
///
/// Times are monotonic `Duration`s since the device was started (the device captures a
/// `ContinuousClock` origin in `start()`).
public struct RowerLink: Sendable {
    /// Watchdog result: `.stale` after 6 s without a valid frame (show *reconnecting*,
    /// keep the link), `.dead` after 12 s (drop the link and reconnect). UC-02 AC1; the
    /// grace hides short console dropouts (S11c Decision 1).
    public enum Liveness: Equatable, Sendable {
        case ok, stale, dead
    }

    public static let staleAfter: Duration = .seconds(6)
    public static let deadAfter: Duration = .seconds(12)
    public static let frameLogLimit = 200

    public private(set) var deviceInfo: DeviceInfo?
    public private(set) var reading: RowerReading?
    /// Totals; kept by `resetConnection` and `forgetDevice`, cleared only by `resetTotals`.
    public private(set) var totals = CounterAccumulator()
    /// Last 200 entries, newest first.
    public private(set) var frameLog: [FrameLogEntry] = []
    public private(set) var lastCommand: RowerCommand?
    /// Time of the last valid frame (status or device info).
    public private(set) var lastValidFrameAt: Duration?
    /// Set when a device info names a machine other than a rower (UC-01 AC4). While it is set,
    /// `nextCommand` must not be used: the device drops the link before sending anything else.
    /// Cleared by `forgetDevice`.
    public private(set) var unsupportedMachine: CardiofitMachine?

    private var buffer = FrameBuffer()
    private var echoMode = false
    private var echoLevel = false
    /// Start of the current link; the watchdog counts from here until a frame arrives.
    private var linkStartedAt: Duration?
    private var nextLogID = 0

    public init() {}

    /// Device info, or the fallback (metric, motorised, levels 1-24) when none has arrived.
    public var effectiveInfo: DeviceInfo { deviceInfo ?? .fallback }

    /// Feeds one notification (or any chunk of received bytes).
    public mutating func receive(_ bytes: [UInt8], at: Duration) {
        for received in buffer.append(bytes) {
            switch received.frame {
            case .status(let status):
                lastValidFrameAt = at
                apply(status, at: at)
            case .deviceInfo(let info):
                lastValidFrameAt = at
                deviceInfo = info
                if !info.machine.isSupported { unsupportedMachine = info.machine }
            case .unknown:
                break
            }
            log(.received, received.bytes, Self.summary(of: received.frame), at: at)
        }
    }

    /// Builds the next command for `desired` and records it as sent. The level is clamped to
    /// the effective level range. Echo bits set by any status since the previous command are
    /// sent once, then cleared (§4.2/§5.1: set bits go back in the next command, so a flag
    /// is not lost when two statuses arrive between two commands).
    public mutating func nextCommand(for desired: DesiredState, at: Duration) -> RowerCommand {
        let info = effectiveInfo
        let level = min(max(desired.level, info.levelRange.lowerBound), info.levelRange.upperBound)
        let command = RowerCommand(runState: desired.runState, level: level, kind: info.kind,
                                   echoMode: echoMode, echoLevel: echoLevel)
        echoMode = false
        echoLevel = false
        lastCommand = command
        log(.sent, command.bytes, Self.summary(of: command), at: at)
        return command
    }

    /// Watchdog state at `at`, measured from the last valid frame or, if none arrived on the
    /// current link yet, from the link start. `.ok` before any link was started.
    public func liveness(at: Duration) -> Liveness {
        let reference: Duration?
        switch (lastValidFrameAt, linkStartedAt) {
        case let (frame?, link?): reference = max(frame, link)
        case let (frame?, nil): reference = frame
        case let (nil, link?): reference = link
        case (nil, nil): reference = nil
        }
        guard let reference else { return .ok }
        let silence = at - reference
        if silence >= Self.deadAfter { return .dead }
        if silence >= Self.staleAfter { return .stale }
        return .ok
    }

    /// The liveness a device publishes (S11c Decision 2). Link up: `liveness(at:)`. Link down
    /// (CoreBluetooth disconnect, reconnect pending): `.stale` once `staleAfter` has passed
    /// since the last valid frame, or when no frame ever arrived; `.ok` before that, so a
    /// short disconnect shows no *reconnecting*. Never `.dead` while the link is down (there
    /// is no link to drop).
    public func publishedLiveness(linkUp: Bool, at: Duration) -> Liveness {
        if linkUp { return liveness(at: at) }
        guard let lastValidFrameAt, at - lastValidFrameAt < Self.staleAfter else { return .stale }
        return .ok
    }

    /// Call when a (new) link to the same rower is up: drops partial frames and pending echo
    /// bits and restarts the watchdog at `at`. Device info, reading and totals are kept.
    public mutating func resetConnection(at: Duration) {
        buffer.reset()
        echoMode = false
        echoLevel = false
        linkStartedAt = at
    }

    /// Like `resetConnection(at:)`, and also clears device info and reading (different rower,
    /// or the demo switching device type). Totals and the frame log are kept.
    public mutating func forgetDevice(at: Duration) {
        resetConnection(at: at)
        deviceInfo = nil
        reading = nil
        unsupportedMachine = nil
    }

    /// Sets the accumulated totals to 0; counting continues from the console's current values.
    public mutating func resetTotals() {
        totals.zeroTotals()
        reading?.totals = totals
    }

    // MARK: - Private

    private mutating func apply(_ status: StatusMessage, at: Duration) {
        let meters = status.distanceUnits.map { units in
            effectiveInfo.isMetric ? units * 10 : Int((Double(units) * 16.09344).rounded())
        }
        totals.add(distanceMeters: meters, calories: status.calories, strokeCount: status.strokeCount)

        var next = reading ?? RowerReading()
        // Variant-specific and BCD fields keep their previous value when absent or invalid.
        if let rate = status.strokeRate {
            next.strokeRate = rate
            next.strokeRateAt = at
        }
        if let count = status.strokeCount { next.strokeCount = count }
        if let meters { next.distanceMeters = meters }
        if let calories = status.calories { next.calories = calories }
        // These are present in every status; take them as they are (0 / no flag -> nil).
        next.gripHeartRate = status.gripHeartRate
        next.consoleRunState = status.consoleRunState
        next.consoleLevel = status.consoleLevel
        next.levelChangedAtConsole = status.levelChangedAtConsole
        next.receivedAt = at
        next.totals = totals
        reading = next

        echoMode = echoMode || status.modeFlag
        echoLevel = echoLevel || status.levelChangedAtConsole
    }

    private mutating func log(_ direction: FrameLogEntry.Direction, _ bytes: [UInt8],
                              _ summary: String, at: Duration) {
        frameLog.insert(FrameLogEntry(id: nextLogID, at: at, direction: direction,
                                      bytes: bytes, summary: summary), at: 0)
        nextLogID += 1
        if frameLog.count > Self.frameLogLimit {
            frameLog.removeLast(frameLog.count - Self.frameLogLimit)
        }
    }

    private static func summary(of frame: Frame) -> String {
        switch frame {
        case .status(let s):
            let first = s.flags & 0x10 != 0 ? "spm \(text(s.strokeRate))" : "strokes \(text(s.strokeCount))"
            return "status \(first) dist \(text(s.distanceUnits)) kcal \(text(s.calories))"
                + " hr \(text(s.gripHeartRate)) mode \(s.modeFlag ? 1 : 0)"
                + " lvlChg \(s.levelChangedAtConsole ? 1 : 0)"
                + " state \(s.consoleRunState.map { "\($0)" } ?? "-") level \(text(s.consoleLevel))"
        case .deviceInfo(let i):
            return "info type \(String(i.typeCode, radix: 16, uppercase: true)) \(i.kind) \(i.isMetric ? "metric" : "imperial")"
                + " levels \(i.levelRange.lowerBound)-\(i.levelRange.upperBound)"
        case .unknown(let bytes):
            return "unknown \(bytes.count) bytes"
        }
    }

    private static func summary(of command: RowerCommand) -> String {
        "command \(command.runState) level \(command.level)"
            + (command.echoMode ? " echoMode" : "") + (command.echoLevel ? " echoLevel" : "")
    }

    private static func text(_ value: Int?) -> String {
        value.map(String.init) ?? "-"
    }
}
