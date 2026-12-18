/// Console stroke rate, smoothed (UC-09 AC4, "Console, smoothed"): the console's value is
/// the average of the last strokes and reads high in the first minutes. Each reading in the
/// last 20 s gives a stroke duration 60 / value; the shown rate is 60 / mean duration.
public struct StrokeRateSmoother: Equatable, Sendable {
    public static let window: Duration = .seconds(20)

    private var readings: [(at: Duration, duration: Double)] = []

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.readings.elementsEqual(rhs.readings) { $0 == $1 }
    }

    /// Adds one stroke-rate reading (call once per received reading); 0 is ignored.
    public mutating func add(_ value: Int, at: Duration) {
        guard value > 0 else { return }
        readings.append((at, 60.0 / Double(value)))
        readings.removeAll { $0.at < at - Self.window }
    }

    public var value: Int? {
        guard !readings.isEmpty else { return nil }
        let mean = readings.reduce(0.0) { $0 + $1.duration } / Double(readings.count)
        return Int((60 / mean).rounded())
    }

    public mutating func reset() { readings = [] }
}

/// Light smoothing of the heart rate relayed by the console (S06 K17): the rounded mean of
/// the last 3 readings (about 3 s). A missing value (console sends 0) clears it, so an absent
/// heart rate shows at once.
public struct RowerHeartRateSmoother: Equatable, Sendable {
    public static let count = 3
    /// Readings older than this (relative to the newest) are dropped.
    public static let maxAge: Duration = .seconds(5)

    private var readings: [(at: Duration, bpm: Int)] = []

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.readings.elementsEqual(rhs.readings) { $0 == $1 }
    }

    /// Adds one reading; `nil` (no heart rate) clears the history.
    public mutating func add(_ bpm: Int?, at: Duration) {
        guard let bpm else {
            readings = []
            return
        }
        readings.append((at, bpm))
        readings.removeAll { $0.at < at - Self.maxAge }
        if readings.count > Self.count { readings.removeFirst(readings.count - Self.count) }
    }

    public var value: Int? {
        guard !readings.isEmpty else { return nil }
        let sum = readings.reduce(0) { $0 + $1.bpm }
        return Int((Double(sum) / Double(readings.count)).rounded())
    }
}
