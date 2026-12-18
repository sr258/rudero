import Foundation

/// One stroke-rate estimate for the SPM display and the pace (UC-09 AC4).
///
/// Points (time, stroke count) come only from new readings, at most one per second; the 1 s
/// tick only reads the value, so a gap without frames adds nothing and the shown values stay.
/// The slope of the points of the last 30 s (ordinary least squares) is smoothed with a time
/// constant of 5 s: `e += (1 − exp(−dt / 5 s)) × (slope − e)`. The pace is derived from the
/// same value: 500 m / (strokes per second × metres per stroke).
public struct StrokeRateEstimate: Equatable, Sendable {
    public static let window: Duration = .seconds(30)
    /// Shorter spans are too coarse to show (start and resume).
    public static let minimumSpan: Duration = .seconds(6)
    /// No stroke for this long means not rowing (same as `SessionEngine.autoPauseAfter`).
    public static let idleAfter: Duration = .seconds(10)
    /// Smoothing time constant in seconds.
    public static let timeConstant = 5.0
    /// Metres per stroke assumed until the shown distance reaches `measuredFrom`.
    public static let assumedMetersPerStroke = 5.0
    public static let measuredFrom = 1000

    private struct Point: Equatable, Sendable {
        var at: Duration
        var strokes: Int
    }

    private var points: [Point] = []
    private var estimate: Double?
    private var estimateAt: Duration?
    private var lastIncreaseAt: Duration?
    private var distance = 0
    private var strokes = 0

    public init() {}

    /// Adds the shown totals of a new reading (`at` = the reading's time). Ignored when the
    /// newest point is less than a second older.
    public mutating func add(strokes: Int, distanceMeters: Int, at: Duration) {
        if let last = points.last {
            guard at - last.at >= .seconds(1) else { return }
            if strokes > last.strokes { lastIncreaseAt = at }
        } else {
            lastIncreaseAt = at
        }
        points.append(Point(at: at, strokes: strokes))
        points.removeAll { $0.at < at - Self.window }
        distance = distanceMeters
        self.strokes = strokes

        guard let slope = slope else { return }
        if let e = estimate, let previous = estimateAt {
            let dt = (at - previous) / .seconds(1)
            estimate = e + (1 - exp(-dt / Self.timeConstant)) * (slope - e)
        } else {
            estimate = slope
        }
        estimateAt = at
    }

    private var span: Duration {
        guard let first = points.first, let last = points.last else { return .zero }
        return last.at - first.at
    }

    /// Strokes per minute from the least-squares slope, once the points span `minimumSpan`.
    private var slope: Double? {
        guard points.count >= 2, span >= Self.minimumSpan else { return nil }
        let t0 = points[0].at
        let xs = points.map { ($0.at - t0) / .seconds(1) }
        let ys = points.map { Double($0.strokes) }
        let n = Double(points.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var sxx = 0.0, sxy = 0.0
        for (x, y) in zip(xs, ys) {
            sxx += (x - meanX) * (x - meanX)
            sxy += (x - meanX) * (y - meanY)
        }
        guard sxx > 0 else { return nil }
        return 60 * sxy / sxx
    }

    private func isIdle(at: Duration) -> Bool {
        guard let lastIncreaseAt else { return true }
        return at - lastIncreaseAt > Self.idleAfter
    }

    /// Smoothed strokes per minute, or `nil` while warming up or idle.
    public func strokesPerMinute(at: Duration) -> Double? {
        guard let estimate, !isIdle(at: at) else { return nil }
        return max(0, estimate)
    }

    /// Rounded strokes per minute.
    public func rate(at: Duration) -> Int? {
        strokesPerMinute(at: at).map { Int($0.rounded()) }
    }

    /// Metres per stroke: 5 m until 1000 m are shown, then distance / strokes (0.1 m).
    private var metersPerStroke: Double {
        guard distance >= Self.measuredFrom, strokes > 0 else { return Self.assumedMetersPerStroke }
        return (Double(distance) / Double(strokes) * 10).rounded() / 10
    }

    /// Time per 500 m from the same estimate, or `nil` when no rate is available.
    public func pace(at: Duration) -> Duration? {
        guard let spm = strokesPerMinute(at: at), spm > 0 else { return nil }
        let seconds = 500 / (spm / 60 * metersPerStroke)
        guard seconds.isFinite, seconds < 100_000 else { return nil }
        return .milliseconds(Int((seconds * 1000).rounded()))
    }

    /// `true` while there is no estimate yet and the user has not been idle for `idleAfter`:
    /// the console value may be shown.
    public func isWarmingUp(at: Duration) -> Bool {
        estimate == nil && !points.isEmpty && !isIdle(at: at)
    }

    /// Drops all points (used when a session starts or resumes).
    public mutating func reset() {
        self = StrokeRateEstimate()
    }
}
