/// Why a cooldown is offered and what it is called (UC-08 AC8).
public enum CooldownTitle: Equatable, Sendable {
    case targetReached
    case workoutComplete
}

public enum CooldownRules {
    /// A cooldown is offered after a reached target (targets, interval workouts, programs),
    /// never after a manual End and never for Just row (it has no target).
    public static func offered(endReason: EndReason, target: SessionTarget?) -> Bool {
        endReason == .targetReached && target != nil
    }

    /// "Target reached" for time, distance, calorie and stroke targets; "Workout complete"
    /// for interval workouts and programs.
    public static func title(for target: SessionTarget) -> CooldownTitle {
        switch target {
        case .time, .distance, .calories, .strokes: .targetReached
        case .intervals, .program: .workoutComplete
        }
    }
}

/// Levels of a cooldown (UC-08 AC8).
public enum CooldownLevel {
    /// The lowest device level up to one below the end level (the lowest level when the end
    /// level is already the lowest).
    public static func bounds(endLevel: Int, range: ClosedRange<Int>) -> ClosedRange<Int> {
        let upper = min(range.upperBound, max(range.lowerBound, endLevel - 1))
        return range.lowerBound...upper
    }

    /// The remembered level, or half the end level, clamped to the bounds.
    public static func preset(last: Int?, endLevel: Int, range: ClosedRange<Int>) -> Int {
        let bounds = bounds(endLevel: endLevel, range: range)
        let level = last ?? max(range.lowerBound, endLevel / 2)
        return min(max(level, bounds.lowerBound), bounds.upperBound)
    }
}

/// What a cooldown adds to a workout; stored apart from the result (UC-08 AC8).
public struct CooldownSummary: Codable, Equatable, Sendable {
    public var elapsed: Duration
    public var distanceMeters: Int
    public var strokes: Int
    public var calories: Int
    /// Heart rate estimate (UC-31); `nil` unless a second used the formula.
    public var estimatedCalories: Int?

    public init(elapsed: Duration, distanceMeters: Int, strokes: Int, calories: Int,
                estimatedCalories: Int? = nil) {
        self.estimatedCalories = estimatedCalories
        self.elapsed = elapsed
        self.distanceMeters = distanceMeters
        self.strokes = strokes
        self.calories = calories
    }
}

/// Values of the cooldown section that come from the cooldown samples.
public enum CooldownDetails {
    /// Lowest to highest level, and the first and last heart rate; `nil` where there is none.
    public static func make(samples: [WorkoutSample]) -> (levels: ClosedRange<Int>?, hrStart: Int?, hrEnd: Int?) {
        let levels = samples.compactMap(\.level)
        let range = levels.min().flatMap { low in levels.max().map { low...$0 } }
        let hrs = samples.compactMap(\.hr)
        return (range, hrs.first, hrs.last)
    }
}

/// The cooldown after "Target reached": a separate value type next to the ended
/// `SessionEngine`, so the result stays frozen. It has its own counter baseline (the first
/// reading received) and its own clock, which starts with the first stroke.
///
/// Pure value type without a clock: every call takes `at`, a monotonic time from the same
/// origin as the engine's. There is no pause: it ends with `finish(at:)` or when no stroke
/// came for 10 s.
public struct CooldownSession: Sendable, Equatable {
    public enum Phase: Equatable, Sendable {
        case waitingForStroke
        case running
        case ended
    }

    /// The cooldown ends after this time without a stroke.
    public static let idleEndsAfter: Duration = .seconds(10)

    public private(set) var phase: Phase = .waitingForStroke
    public private(set) var level: Int
    /// Allowed levels (`CooldownLevel.bounds`).
    public let range: ClosedRange<Int>
    public private(set) var kind: RowerKind
    /// Source of the shown stroke rate; may change at any time (setting).
    public var strokeRateSource: StrokeRateSource = .strokeCount
    /// The effective calorie source at Start (UC-31); the estimate runs whatever it is.
    public let calorieSource: CalorieSource

    private struct Totals: Equatable, Sendable {
        var distanceMeters = 0
        var calories = 0
        var strokes = 0

        init() {}
        init(_ counters: CounterAccumulator) {
            distanceMeters = counters.distanceMeters
            calories = counters.calories
            strokes = counters.strokes
        }
    }

    private var baseline: Totals?
    private var latest: RowerReading?
    private var connected = true
    private var strapHeartRate: Int?
    private var lastStrokeTotal: Int?
    /// Time of the first stroke after the baseline; the clock start.
    private var startedAt: Duration?
    private var lastStrokeIncreaseAt: Duration = .zero
    /// Time the cooldown ended: the last stroke for the 10 s rule, the tap for Finish.
    private var endedAt: Duration?
    private var totalsAtEnd: Totals?
    private var lastConsoleLevel: Int?
    private var strokeRates = StrokeRateSmoother()
    private var strokeEstimate = StrokeRateEstimate()
    /// `receivedAt` of the reading last fed into the estimate (never the same reading twice).
    private var lastEstimateReadingAt: Duration?
    private var rowerHeartRate = RowerHeartRateSmoother()
    private var lastStrokeRateAt: Duration?
    private var lastHeartRateAt: Duration?
    private var calorieAccounting: CalorieAccounting?

    /// - Parameters:
    ///   - level: the cooldown level (`CooldownLevel.preset`), clamped to `range`.
    ///   - range: the allowed cooldown levels (`CooldownLevel.bounds`).
    public init(level: Int, range: ClosedRange<Int>, kind: RowerKind, at: Duration,
                calorieProfile: CalorieProfile? = nil, calorieSource: CalorieSource = .console) {
        self.calorieSource = calorieProfile == nil ? .console : calorieSource
        calorieAccounting = calorieProfile.map { CalorieAccounting(estimator: CalorieEstimator(profile: $0)) }
        self.range = range
        self.level = min(max(level, range.lowerBound), range.upperBound)
        self.kind = kind
    }

    // MARK: - Inputs

    /// Processes the latest device state; call on every reading and on the 1 s tick (with
    /// `reading: nil` when nothing new arrived). The first reading is the baseline: counter
    /// jumps in it (strokes counted while the console was paused) are absorbed.
    public mutating func update(reading: RowerReading?, connected: Bool, kind: RowerKind,
                                strapHeartRate: Int? = nil, at: Duration) {
        guard phase != .ended else { return }
        self.strapHeartRate = strapHeartRate
        self.kind = kind

        // The 10 s rule fires first, with the state before this input.
        if phase == .running, at - lastStrokeIncreaseAt >= Self.idleEndsAfter {
            end(at: lastStrokeIncreaseAt)
            return
        }

        if let reading {
            if baseline == nil {
                baseline = Totals(reading.totals)
                lastStrokeTotal = reading.totals.strokes
            }
            latest = reading
            smooth(reading)
            takeOverConsoleLevel(reading)
        }
        self.connected = connected
        guard connected, let reading else {
            if let reading { lastStrokeTotal = max(lastStrokeTotal ?? 0, reading.totals.strokes) }
            return
        }

        let strokes = reading.totals.strokes
        if strokes > (lastStrokeTotal ?? strokes) {
            lastStrokeTotal = strokes
            lastStrokeIncreaseAt = at
            if phase == .waitingForStroke {
                phase = .running
                startedAt = at
                strokeEstimate.reset()
                lastEstimateReadingAt = nil
                strokeRates.reset()
            }
        }
        if phase == .running {
            let totals = shownTotals
            if reading.receivedAt != lastEstimateReadingAt {
                lastEstimateReadingAt = reading.receivedAt
                // Session time, not the device's `receivedAt` (another clock).
                strokeEstimate.add(strokes: totals.strokes, distanceMeters: totals.distanceMeters, at: at)
            }
            accountCalories(at: at)
        }
    }

    /// Level − / + (clamped to the cooldown bounds). No-op on a manual rower and when ended.
    public mutating func changeLevel(by delta: Int) {
        guard canChangeLevel(by: delta) else { return }
        level = min(max(level + delta, range.lowerBound), range.upperBound)
    }

    /// Whether − / + (`delta` = −1 / +1) would change anything.
    public func canChangeLevel(by delta: Int) -> Bool {
        phase != .ended && kind != .manual && range.contains(level + delta)
    }

    /// Finish tapped. Before the first stroke this leaves no cooldown (`summary` is `nil`).
    public mutating func finish(at: Duration) {
        guard phase != .ended else { return }
        end(at: max(at, startedAt ?? at))
    }

    // MARK: - Outputs

    /// State to send to the console: running at the cooldown level until it ended, then paused
    /// at the same level (so the motor stays).
    public var desired: DesiredState {
        DesiredState(runState: phase == .ended ? .paused : .running, level: level)
    }

    /// Cooldown time: 0 until the first stroke; frozen when ended.
    public func elapsed(at: Duration) -> Duration {
        guard let startedAt else { return .zero }
        return max(.zero, (endedAt ?? at) - startedAt)
    }

    /// What the live screen shows; the phase is `.ready` while waiting for the first stroke
    /// and `.ended(.user)` once ended. Feed it to a second `WorkoutRecorder`.
    public func snapshot(at: Duration) -> SessionSnapshot {
        let totals = phase == .ended ? (totalsAtEnd ?? Totals()) : shownTotals
        var countRate: Int?
        var consoleRate: Int?
        if phase == .running {
            let raw = latest?.strokeRate.flatMap { $0 > 0 ? $0 : nil }
            countRate = strokeEstimate.rate(at: at) ?? (strokeEstimate.isWarmingUp(at: at) ? raw : nil)
            if at - lastStrokeIncreaseAt <= StrokeRateEstimate.idleAfter { consoleRate = strokeRates.value ?? raw }
        }
        let selected = selectedHeartRate
        let sessionPhase: SessionPhase
        switch phase {
        case .waitingForStroke: sessionPhase = .ready
        case .running: sessionPhase = .running
        case .ended: sessionPhase = .ended(.user)
        }
        return SessionSnapshot(
            phase: sessionPhase, elapsed: elapsed(at: at), distanceMeters: totals.distanceMeters,
            strokes: totals.strokes, calories: totals.calories,
            strokeRate: strokeRateSource == .strokeCount ? countRate : consoleRate,
            heartRate: selected?.bpm, pace: phase == .running ? strokeEstimate.pace(at: at) : nil,
            level: level, target: nil, targetProgress: nil, targetRemaining: nil,
            heartRateSource: selected?.source,
            consoleStrokeRate: latest?.strokeRate, countStrokeRate: countRate,
            estimatedCalories: accountedEstimate(at: at)?.estimator.kcal, calorieSource: calorieSource)
    }

    /// The stored values; `nil` when the first stroke never came.
    public func summary(at: Duration) -> CooldownSummary? {
        guard startedAt != nil else { return nil }
        let totals = phase == .ended ? (totalsAtEnd ?? Totals()) : shownTotals
        return CooldownSummary(elapsed: elapsed(at: at), distanceMeters: totals.distanceMeters,
                               strokes: totals.strokes, calories: totals.calories,
                               estimatedCalories: accountedEstimate(at: at).flatMap {
                                   $0.estimator.usedFormula ? $0.estimator.kcal : nil })
    }

    // MARK: - Private

    private mutating func end(at: Duration) {
        accountCalories(at: at)
        totalsAtEnd = shownTotals
        endedAt = at
        phase = .ended
    }

    /// Distance, calories and strokes since the baseline, never negative.
    private var shownTotals: Totals {
        var shown = Totals()
        guard let baseline, let counters = latest?.totals else { return shown }
        shown.distanceMeters = max(0, counters.distanceMeters - baseline.distanceMeters)
        shown.calories = max(0, counters.calories - baseline.calories)
        shown.strokes = max(0, counters.strokes - baseline.strokes)
        return shown
    }

    private var selectedHeartRate: (bpm: Int, source: HeartRateSource)? {
        let rower = connected && latest?.gripHeartRate != nil ? rowerHeartRate.value : nil
        return HeartRateSelection.select(strap: strapHeartRate, rower: rower)
    }

    /// The estimator advanced to every whole cooldown second up to `at` (frozen once ended).
    private func accountedEstimate(at: Duration) -> CalorieAccounting? {
        guard var accounting = calorieAccounting else { return nil }
        let console = phase == .ended ? (totalsAtEnd ?? Totals()).calories : shownTotals.calories
        accounting.advance(toSecond: Int(elapsed(at: at).components.seconds),
                           heartRate: selectedHeartRate?.bpm, consoleCalories: console)
        return accounting
    }

    private mutating func accountCalories(at: Duration) {
        if let accounting = accountedEstimate(at: at) { calorieAccounting = accounting }
    }

    private mutating func smooth(_ reading: RowerReading) {
        if let rate = reading.strokeRate, reading.strokeRateAt != lastStrokeRateAt {
            lastStrokeRateAt = reading.strokeRateAt
            if phase == .running { strokeRates.add(rate, at: reading.strokeRateAt) }
        }
        if reading.receivedAt != lastHeartRateAt {
            lastHeartRateAt = reading.receivedAt
            rowerHeartRate.add(reading.gripHeartRate, at: reading.receivedAt)
        }
    }

    /// A level set at the console is taken over, clamped to the bounds (like UC-07 AC4). Only
    /// a new value counts; the flag stays set for several frames.
    private mutating func takeOverConsoleLevel(_ reading: RowerReading) {
        guard reading.levelChangedAtConsole else {
            lastConsoleLevel = nil
            return
        }
        guard kind != .manual, let consoleLevel = reading.consoleLevel,
              consoleLevel != lastConsoleLevel else { return }
        lastConsoleLevel = consoleLevel
        level = min(max(consoleLevel, range.lowerBound), range.upperBound)
    }
}
