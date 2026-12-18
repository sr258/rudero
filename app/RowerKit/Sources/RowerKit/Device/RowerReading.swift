/// Latest values from the console, merged across the alternating status variants
/// (stroke rate / stroke count), plus the accumulated totals.
public struct RowerReading: Equatable, Sendable {
    /// Strokes per minute (from the stroke-rate variant).
    public var strokeRate: Int?
    /// Time the stroke rate was received; tells a new stroke-rate reading from a kept one
    /// (the stroke-count variant keeps the previous rate).
    public var strokeRateAt: Duration
    /// Console stroke counter (from the stroke-count variant).
    public var strokeCount: Int?
    /// Console distance in meters (converted from 0.01 mi on imperial consoles).
    public var distanceMeters: Int?
    public var calories: Int?
    /// Heart rate relayed by the console (hand grips or a chest strap paired with the
    /// console); `nil` when the console sends 0.
    public var gripHeartRate: Int?
    /// Run state reported by the console; `nil` when the last status did not carry one.
    public var consoleRunState: RunState?
    /// Level of the console; `nil` when the console sends 0.
    public var consoleLevel: Int?
    public var levelChangedAtConsole: Bool
    /// Time of the last status, monotonic since the device was started.
    public var receivedAt: Duration
    /// Totals that survive console counter resets.
    public var totals: CounterAccumulator

    public init(strokeRate: Int? = nil, strokeCount: Int? = nil, distanceMeters: Int? = nil,
                calories: Int? = nil, gripHeartRate: Int? = nil, consoleRunState: RunState? = nil,
                consoleLevel: Int? = nil, levelChangedAtConsole: Bool = false,
                receivedAt: Duration = .zero, totals: CounterAccumulator = CounterAccumulator(),
                strokeRateAt: Duration = .zero) {
        self.strokeRate = strokeRate
        self.strokeRateAt = strokeRateAt
        self.strokeCount = strokeCount
        self.distanceMeters = distanceMeters
        self.calories = calories
        self.gripHeartRate = gripHeartRate
        self.consoleRunState = consoleRunState
        self.consoleLevel = consoleLevel
        self.levelChangedAtConsole = levelChangedAtConsole
        self.receivedAt = receivedAt
        self.totals = totals
    }
}
