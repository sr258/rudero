/// Why a session is paused.
public enum PauseReason: Equatable, Sendable {
    /// The user tapped Pause (UC-08 AC1).
    case user
    /// No stroke for 10 s (UC-08 AC3).
    case auto
    /// The console reported *paused* or *stopped* from its own buttons (UC-08 AC2).
    case console
    /// The connection to the rower dropped (UC-02 AC1).
    case connection
}

/// Why a session ended.
public enum EndReason: Equatable, Sendable {
    case user
    case targetReached
}

/// Phase of a session.
public enum SessionPhase: Equatable, Sendable {
    /// Live screen open, clock at 0, waiting for the first stroke, Start or the console (UC-05 AC2).
    case ready
    case running
    case paused(PauseReason)
    case ended(EndReason)
}

/// What the live screen shows (UC-09).
public struct SessionSnapshot: Equatable, Sendable {
    public var phase: SessionPhase
    /// Workout time: sum of the running intervals.
    public var elapsed: Duration
    public var distanceMeters: Int
    public var strokes: Int
    public var calories: Int
    /// Shown stroke rate from the chosen source (UC-09 AC4); `nil` unless running.
    public var strokeRate: Int?
    /// Selected heart rate: the strap when present, else the value relayed by the rower.
    public var heartRate: Int?
    public var heartRateSource: HeartRateSource?
    /// Time per 500 m, smoothed (UC-09 AC4); `nil` shows `--:--`.
    public var pace: Duration?
    public var level: Int
    public var target: SessionTarget?
    /// Progress towards the target, 0…1 (UC-06 AC2).
    public var targetProgress: Double?
    /// Remaining amount in the target's unit: seconds, meters, kcal or strokes (UC-06 AC2).
    public var targetRemaining: Int?
    /// Current phase of an interval workout (UC-10 AC3); `nil` for other sessions.
    public var interval: IntervalStatus?
    /// Current segment of a resistance program (UC-11 AC4); `nil` for other sessions.
    public var program: ProgramStatus?
    /// The console's last stroke-rate reading, unsmoothed, in every phase (not shown).
    public var consoleStrokeRate: Int?
    /// Stroke rate from the stroke count, whatever the chosen source (not shown).
    public var countStrokeRate: Int?
    /// The level follows a race reference and cannot be changed (UC-14 AC5).
    public var levelLocked: Bool
    /// Heart rate calorie estimate (UC-31); `nil` without a calorie profile. `calories` stays the console value.
    public var estimatedCalories: Int?
    /// The source the screens show (the session's effective source, S09b Decision 9).
    public var calorieSource: CalorieSource

    /// The calories every screen shows: the estimate when the source is `.estimate` and one exists.
    public var shownCalories: (kcal: Int, isEstimate: Bool) {
        CalorieDisplay.value(console: calories, estimate: estimatedCalories, source: calorieSource)
    }

    public init(phase: SessionPhase, elapsed: Duration, distanceMeters: Int, strokes: Int,
                calories: Int, strokeRate: Int?, heartRate: Int?, pace: Duration?, level: Int,
                target: SessionTarget?, targetProgress: Double?, targetRemaining: Int?,
                heartRateSource: HeartRateSource? = nil, interval: IntervalStatus? = nil,
                program: ProgramStatus? = nil, consoleStrokeRate: Int? = nil,
                countStrokeRate: Int? = nil, levelLocked: Bool = false,
                estimatedCalories: Int? = nil, calorieSource: CalorieSource = .console) {
        self.estimatedCalories = estimatedCalories
        self.calorieSource = calorieSource
        self.levelLocked = levelLocked
        self.consoleStrokeRate = consoleStrokeRate
        self.countStrokeRate = countStrokeRate
        self.phase = phase
        self.elapsed = elapsed
        self.distanceMeters = distanceMeters
        self.strokes = strokes
        self.calories = calories
        self.strokeRate = strokeRate
        self.heartRate = heartRate
        self.heartRateSource = heartRateSource
        self.pace = pace
        self.level = level
        self.target = target
        self.targetProgress = targetProgress
        self.targetRemaining = targetRemaining
        self.interval = interval
        self.program = program
    }
}

/// Result of an ended session (UC-08 AC4; summary and saving with S04).
public struct SessionResult: Equatable, Sendable {
    public var elapsed: Duration
    public var distanceMeters: Int
    public var strokes: Int
    public var calories: Int
    /// elapsed × 500 / distance; `nil` when the distance is 0.
    public var averagePace: Duration?
    public var target: SessionTarget?
    public var targetReached: Bool
    /// Heart rate estimate (UC-31); `nil` unless a second used the formula.
    public var estimatedCalories: Int?
    /// The effective calorie source at Start.
    public var calorieSource: CalorieSource?

    public init(elapsed: Duration, distanceMeters: Int, strokes: Int, calories: Int,
                averagePace: Duration?, target: SessionTarget?, targetReached: Bool,
                estimatedCalories: Int? = nil, calorieSource: CalorieSource? = nil) {
        self.estimatedCalories = estimatedCalories
        self.calorieSource = calorieSource
        self.elapsed = elapsed
        self.distanceMeters = distanceMeters
        self.strokes = strokes
        self.calories = calories
        self.averagePace = averagePace
        self.target = target
        self.targetReached = targetReached
    }
}

/// State machine of one session (UC-05, UC-06, UC-07, UC-08, UC-02 engine part).
///
/// Pure value type without a clock: every call takes `at`, a monotonic time from one origin
/// owned by the caller. Shown values are the console totals minus the totals when the session
/// was created (the baseline, UC-05 AC3).
public struct SessionEngine: Sendable {
    /// Sessions with less workout time are discarded (UC-08 AC5).
    public static let minimumDuration: Duration = .seconds(10)
    /// Auto-pause after this time without a stroke (UC-08 AC3).
    public static let autoPauseAfter: Duration = .seconds(10)

    public private(set) var phase: SessionPhase = .ready
    public let target: SessionTarget?
    public private(set) var level: Int
    public private(set) var levelRange: ClosedRange<Int>
    public private(set) var kind: RowerKind
    public let autoPause: Bool
    /// Result once the session ended with one (target reached, or `end` after ≥ 10 s).
    public private(set) var result: SessionResult?

    private struct Totals: Sendable {
        var distanceMeters: Int
        var calories: Int
        var strokes: Int

        static let zero = Totals(distanceMeters: 0, calories: 0, strokes: 0)

        init(distanceMeters: Int, calories: Int, strokes: Int) {
            self.distanceMeters = distanceMeters
            self.calories = calories
            self.strokes = strokes
        }

        init(_ counters: CounterAccumulator) {
            distanceMeters = counters.distanceMeters
            calories = counters.calories
            strokes = counters.strokes
        }
    }

    private var baseline: Totals?
    /// The source for calorie targets and the result (UC-31); `.estimate` only with a profile.
    public let calorieSource: CalorieSource
    private var calorieAccounting: CalorieAccounting?
    /// What the console counted while the session was paused (UC-08 AC7); not shown.
    private var dropped = Totals.zero
    /// Console counters of the previous reading.
    private var lastCounters: Totals?
    private var latest: RowerReading?
    private var connected = true
    private var strapHeartRate: Int?
    /// Workout time of the finished running intervals.
    private var accumulated: Duration = .zero
    /// Start of the current running interval.
    private var runningSince: Duration?
    private var lastStrokeTotal: Int?
    private var lastStrokeIncreaseAt: Duration = .zero
    private var lastConsoleRunState: RunState?
    private var lastConsoleLevel: Int?
    private var strokeRates = StrokeRateSmoother()
    private var strokeEstimate = StrokeRateEstimate()
    /// `receivedAt` of the reading last fed into the estimate (never the same reading twice).
    private var lastEstimateReadingAt: Duration?
    /// Source of the shown stroke rate; may change at any time (setting).
    public var strokeRateSource: StrokeRateSource = .strokeCount
    private var rowerHeartRate = RowerHeartRateSmoother()
    /// Times of the last stroke-rate reading and the last status fed into the smoothers.
    private var lastStrokeRateAt: Duration?
    private var lastHeartRateAt: Duration?

    /// Interval workout (UC-10): the flattened phases, empty for other targets.
    private let plannedPhases: [PlannedPhase]
    private var phaseIndex = 0
    /// Workout time and shown distance when the current phase started.
    private var phaseStartElapsed: Duration = .zero
    private var phaseStartDistance = 0

    /// Resistance program (UC-11): the chosen run, nil for other targets.
    private let programRun: ProgramRun?
    private let program: ResistanceProgram?
    /// In-session shift of the whole profile (− / +, console level), within `programOffsetRange`.
    private var programOffset = 0
    private var programSegment = 0

    /// Race against a saved workout (UC-14 AC5): its level curve by workout second.
    private let raceLevels: RaceLevelSchedule?

    /// - Parameters:
    ///   - reading: the latest reading when the live screen opens; its totals are the baseline.
    ///     If `nil`, the first reading passed to `update` sets the baseline.
    ///   - raceLevels: the reference's levels of a race against a saved workout; while the rower is
    ///     not manual the level follows them and is locked (UC-14 AC5, UC-07 AC4 exception).
    public init(target: SessionTarget?, level: Int, levelRange: ClosedRange<Int>, kind: RowerKind,
                autoPause: Bool, reading: RowerReading?, at: Duration,
                raceLevels: RaceLevelSchedule? = nil, calorieProfile: CalorieProfile? = nil,
                calorieSource: CalorieSource = .console) {
        self.target = target
        self.calorieSource = calorieProfile == nil ? .console : calorieSource
        calorieAccounting = calorieProfile.map { CalorieAccounting(estimator: CalorieEstimator(profile: $0)) }
        self.raceLevels = raceLevels
        self.levelRange = levelRange
        self.level = level.clamped(to: levelRange)
        self.kind = kind
        self.autoPause = autoPause
        if case .intervals(let workout) = target {
            plannedPhases = workout.phases
        } else {
            plannedPhases = []
        }
        if case .program(let run) = target,
           let found = ResistanceProgram.classic.first(where: { $0.id == run.programID }) {
            programRun = run
            program = found
        } else {
            programRun = nil
            program = nil
        }
        if let reading {
            takeBaseline(reading)
            smooth(reading)
        }
        // Phase 0 applies its level already in *ready*, so the first command carries it.
        if !plannedPhases.isEmpty { enterPhase(0, elapsed: .zero, distance: 0, at: at) }
        // Likewise segment 0 of a program.
        applyProgramLevel(elapsed: .zero)
        // And the race reference's level at 0:00, so the console moves there before the first stroke.
        applyRaceLevel(elapsed: .zero)
    }

    // MARK: - Inputs

    /// Processes the latest device state. Called on every new reading, connection change and
    /// on a 1 s tick; calling it again with the same input changes nothing.
    public mutating func update(reading: RowerReading?, connected: Bool,
                                levelRange: ClosedRange<Int>, kind: RowerKind,
                                strapHeartRate: Int? = nil, at: Duration) {
        guard !isEnded else { return }
        self.strapHeartRate = strapHeartRate
        self.levelRange = levelRange
        self.kind = kind
        level = level.clamped(to: levelRange)
        if programRun != nil { programOffset = programOffset.clamped(to: programOffsetRange) }

        // Time-based events up to `at`, with the state before this input.
        advance(to: at)
        guard !isEnded else { return }
        applyProgramLevel(elapsed: elapsed(at: at))
        applyRaceLevel(elapsed: elapsed(at: at))

        if let reading {
            if baseline == nil { takeBaseline(reading) }
            dropPausedIncrease(reading, at: at)
            latest = reading
            smooth(reading)
            takeOverConsoleLevel(reading)
        }
        self.connected = connected

        if !connected {
            // UC-02 AC1. Start triggers are ignored while disconnected (Decision 8).
            if phase == .running { pause(.connection, at: at) }
            if let reading { lastStrokeTotal = max(lastStrokeTotal ?? 0, reading.totals.strokes) }
            return
        }

        if let reading {
            followConsole(reading, at: at)
            detectStroke(reading, at: at)
        }

        if phase == .running {
            let totals = shownTotals
            // `receivedAt` only identifies a new reading: it is device time, `at` is session time
            // (the update runs on every new reading, so `at` is its arrival on the session clock).
            if let reading, reading.receivedAt != lastEstimateReadingAt {
                lastEstimateReadingAt = reading.receivedAt
                strokeEstimate.add(strokes: totals.strokes, distanceMeters: totals.distanceMeters, at: at)
            }
            accountCalories(at: at)
            checkCounterTarget(at: at)
        }
    }

    /// Start tapped in *ready* (UC-05 AC2). Ignored while disconnected (Decision 8: *ready*
    /// stays *ready*, start triggers are ignored until the rower is back).
    public mutating func start(at: Duration) {
        guard phase == .ready, connected else { return }
        enterRunning(at: at)
        skipCurrentReadingForEstimate()
    }

    /// Pause tapped (UC-08 AC1, AC6): pauses a running or otherwise paused session.
    public mutating func pause(at: Duration) {
        switch phase {
        case .running:
            pause(.user, at: at)
            userPausedAt = at
        case .paused(.user), .paused(.console):
            // A repeated Pause keeps the first grace start; a console pause stays hard.
            break
        case .paused:
            phase = .paused(.user)
            userPausedAt = at
        case .ready, .ended: break
        }
    }

    /// Resume tapped (UC-08 AC1, UC-02 AC2).
    public mutating func resume(at: Duration) {
        guard case .paused = phase else { return }
        enterRunning(at: at)
        skipCurrentReadingForEstimate()
    }

    /// A tap starts or resumes between readings: the reading present then is from before the
    /// run (the next tick passes it again) and must not become a stroke-rate point at its
    /// old time.
    private mutating func skipCurrentReadingForEstimate() {
        if phase == .running { lastEstimateReadingAt = latest?.receivedAt }
    }

    /// Ends the session (UC-08 AC4). Returns `nil` (discarded) when the workout time is
    /// below 10 s (UC-08 AC5); a reached target always has a result.
    @discardableResult
    public mutating func end(at: Duration) -> SessionResult? {
        guard !isEnded else { return result }
        stopClock(at: at)
        phase = .ended(.user)
        result = accumulated >= Self.minimumDuration ? makeResult(targetReached: false) : nil
        return result
    }

    /// Level − / + (UC-07 AC2, AC3): clamped to the device range.
    /// No-op while the level is locked for a race (UC-14 AC5).
    public mutating func changeLevel(by delta: Int) {
        guard !isEnded, !levelLocked else { return }
        if programRun != nil {
            // The offset shifts the whole remaining profile (UC-07 AC5, UC-11 AC3).
            programOffset = (programOffset + delta).clamped(to: programOffsetRange)
            applyProgramLevel(segment: programSegment)
            return
        }
        level = (level + delta).clamped(to: levelRange)
    }

    /// Whether − / + (`delta` = −1 / +1) would change anything; false at a bound (UC-07 AC5).
    public func canChangeLevel(by delta: Int) -> Bool {
        guard !isEnded, !levelLocked else { return false }
        if programRun != nil { return programOffsetRange.contains(programOffset + delta) }
        return levelRange.contains(level + delta)
    }

    // MARK: - Outputs

    /// The level follows the race reference (UC-14 AC5): a schedule is set and the rower, as known
    /// now, is not manual (device info can arrive after the start).
    public var levelLocked: Bool {
        raceLevels != nil && kind != .manual
    }

    /// Workout time: the sum of the running intervals.
    public func elapsed(at: Duration) -> Duration {
        guard let runningSince, at > runningSince else { return accumulated }
        return accumulated + (at - runningSince)
    }

    /// State to send to the console (UC-05 AC3, UC-08 AC1/AC3/AC4, UC-06 AC3): *running* in
    /// *ready*, *running*, auto-paused and connection-paused (so the next stroke is counted);
    /// *running* also in a user pause (soft pause: the console keeps counting strokes, UC-08 AC1);
    /// *paused* when paused by the console, and when ended. *Stopped* is never
    /// sent: its command carries level `00`, which moves the resistance motor (S03 F2); the
    /// console keeps the current level instead.
    public var desired: DesiredState {
        let runState: RunState
        switch phase {
        case .ready, .running, .paused(.auto), .paused(.connection), .paused(.user): runState = .running
        case .paused(.console), .ended: runState = .paused
        }
        return DesiredState(runState: runState, level: level)
    }

    public func snapshot(at: Duration) -> SessionSnapshot {
        let totals = shownTotals
        let elapsed = elapsed(at: at)
        var progress: Double?
        var remaining: Int?
        let estimated = accountedEstimate(at: at)?.estimator.kcal
        if let target, plannedPhases.isEmpty {
            let shownCalories = calorieSource == .estimate ? (estimated ?? totals.calories) : totals.calories
            let (value, goal) = Self.progressValues(
                target, elapsed: elapsed,
                totals: (totals.distanceMeters, shownCalories, totals.strokes))
            progress = min(1, max(0, value / Double(goal)))
            switch target {
            case .time, .program:
                // Countdown in whole seconds, rounded up (shows 0 only when reached).
                remaining = max(0, goal - Int(value.rounded(.down)))
            default:
                remaining = max(0, goal - Int(value))
            }
        }
        // The last reading's rower value is stale while the rower is disconnected (UC-03 AC5).
        let selected = selectedHeartRate
        var countRate: Int?
        var consoleRate: Int?
        if phase == .running {
            let raw = latest?.strokeRate.flatMap { $0 > 0 ? $0 : nil }
            countRate = strokeEstimate.rate(at: at) ?? (strokeEstimate.isWarmingUp(at: at) ? raw : nil)
            // The reading that starts or resumes the session arrives before `.running` and is
            // not in the smoother: show it until the next reading (UC-09 AC4).
            if at - lastStrokeIncreaseAt <= StrokeRateEstimate.idleAfter { consoleRate = strokeRates.value ?? raw }
        }
        return SessionSnapshot(
            phase: phase, elapsed: elapsed, distanceMeters: totals.distanceMeters,
            strokes: totals.strokes, calories: totals.calories,
            strokeRate: strokeRateSource == .strokeCount ? countRate : consoleRate, heartRate: selected?.bpm,
            pace: phase == .running ? strokeEstimate.pace(at: at) : nil,
            level: level, target: target, targetProgress: progress, targetRemaining: remaining,
            heartRateSource: selected?.source,
            interval: intervalStatus(elapsed: elapsed, distance: totals.distanceMeters),
            program: programStatus(elapsed: elapsed),
            consoleStrokeRate: latest?.strokeRate, countStrokeRate: countRate,
            levelLocked: levelLocked, estimatedCalories: estimated, calorieSource: calorieSource)
    }

    // MARK: - Private

    private var isEnded: Bool {
        if case .ended = phase { return true }
        return false
    }

    /// Distance, calories and strokes since the baseline, never negative.
    private var shownTotals: (distanceMeters: Int, calories: Int, strokes: Int) {
        guard let baseline, let counters = latest?.totals else { return (0, 0, 0) }
        return (max(0, counters.distanceMeters - baseline.distanceMeters - dropped.distanceMeters),
                max(0, counters.calories - baseline.calories - dropped.calories),
                max(0, counters.strokes - baseline.strokes - dropped.strokes))
    }

    /// Adds the increase of the console counters since the previous reading to `dropped` when
    /// the session is paused (UC-08 AC7). Called before the reading changes the phase. Counts
    /// instead: increases within the grace window after a Pause tap, and the increase of a
    /// reading with a new stroke that resumes a user or auto pause. Console and connection
    /// pauses drop everything, including a stroke that resumes them; so does any pause while
    /// the rower was disconnected (`connected` is still the state before this reading), e.g.
    /// a Pause tap during a connection loss.
    private mutating func dropPausedIncrease(_ reading: RowerReading, at: Duration) {
        let counters = Totals(reading.totals)
        defer { lastCounters = counters }
        guard let previous = lastCounters, case .paused(let reason) = phase else { return }
        let strokeIncrease = counters.strokes > previous.strokes
        let counts: Bool
        switch reason {
        case _ where !connected:
            counts = false
        case .user:
            let inGrace = userPausedAt.map { at - $0 < Self.userPauseGrace } ?? false
            counts = inGrace || strokeIncrease
        case .auto:
            counts = strokeIncrease
        case .console, .connection:
            counts = false
        }
        guard !counts else { return }
        dropped.distanceMeters += max(0, counters.distanceMeters - previous.distanceMeters)
        dropped.calories += max(0, counters.calories - previous.calories)
        dropped.strokes += max(0, counters.strokes - previous.strokes)
    }

    private mutating func takeBaseline(_ reading: RowerReading) {
        baseline = Totals(reading.totals)
        lastCounters = baseline
        latest = reading
        lastStrokeTotal = reading.totals.strokes
    }

    /// Feeds a new stroke-rate reading and a new status's rower heart rate into the
    /// smoothers; a repeated reading (same times) adds nothing.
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

    /// Grace time after a Pause tap in which strokes do not resume the session (UC-08 AC1).
    public static let userPauseGrace: Duration = .seconds(3)

    private var userPausedAt: Duration?

    private mutating func enterRunning(at: Duration) {
        guard connected else {
            // Resume while disconnected: running without a connection would count time
            // without data (UC-02 AC1); the next stroke after reconnecting resumes.
            phase = .paused(.connection)
            return
        }
        phase = .running
        runningSince = at
        lastStrokeIncreaseAt = at
        strokeEstimate.reset()
        lastEstimateReadingAt = nil
        strokeRates.reset()
    }

    private mutating func pause(_ reason: PauseReason, at: Duration) {
        stopClock(at: at)
        phase = .paused(reason)
    }

    private mutating func stopClock(at: Duration) {
        accountCalories(at: at)
        accumulated = elapsed(at: at)
        runningSince = nil
    }

    /// Auto-pause (UC-08 AC3), the time target (UC-06 AC3) and the end of timed interval
    /// phases (UC-10), whichever comes first; several phase boundaries per call are processed
    /// in order.
    private mutating func advance(to at: Duration) {
        while phase == .running, let runningSince {
            var boundaryTime: Duration?
            if let seconds = timeLimitSeconds {
                boundaryTime = runningSince + (.seconds(seconds) - accumulated)
            } else if let current = currentPhase, case .time(let seconds) = current.phase.length {
                boundaryTime = runningSince + (phaseStartElapsed + .seconds(seconds) - accumulated)
            }
            // No auto-pause in rest phases (UC-10 AC1): not rowing is the point of a rest.
            let inRest = currentPhase.map { !$0.isWork } ?? false
            let autoPauseTime: Duration? = autoPause && !inRest
                ? lastStrokeIncreaseAt + Self.autoPauseAfter : nil

            if let boundaryTime, boundaryTime <= at, autoPauseTime.map({ boundaryTime <= $0 }) ?? true {
                if plannedPhases.isEmpty || phaseIndex == plannedPhases.count - 1 {
                    reachTarget(at: boundaryTime)
                    return
                }
                enterPhase(phaseIndex + 1, elapsed: elapsed(at: boundaryTime),
                           distance: shownTotals.distanceMeters, at: boundaryTime)
            } else if let autoPauseTime, autoPauseTime <= at {
                // The clock stops at the detection time; the 10 s before count (no rollback).
                pause(.auto, at: autoPauseTime)
                return
            } else {
                return
            }
        }
    }

    /// Workout seconds at which the session ends: a time target or the program duration
    /// (also for an unknown program id, which then rows like a time target).
    private var timeLimitSeconds: Int? {
        switch target {
        case .time(let seconds): seconds
        case .program(let run): run.totalSeconds
        default: nil
        }
    }

    private var programLevels: [Int] {
        guard let programRun, let program else { return [] }
        return program.levels(peak: programRun.peakLevel, range: levelRange)
    }

    private var programOffsetRange: ClosedRange<Int> {
        guard let program else { return 0...0 }
        return program.offsetRange(levels: programLevels, range: levelRange)
    }

    /// Sets `level` to the current segment's level plus the offset (clamped to the range).
    private mutating func applyProgramLevel(elapsed: Duration) {
        guard let programRun else { return }
        applyProgramLevel(segment: programRun.segment(atSeconds: Int(elapsed.components.seconds)))
    }

    private mutating func applyProgramLevel(segment: Int) {
        programSegment = segment
        let levels = programLevels
        guard levels.indices.contains(segment) else { return }
        level = (levels[segment] + programOffset).clamped(to: levelRange)
    }

    /// Sets `level` to the race reference's level at the current workout second (clamped). Workout
    /// time, not wall time: a pause does not advance the curve.
    private mutating func applyRaceLevel(elapsed: Duration) {
        guard levelLocked, let raceLevels else { return }
        level = raceLevels.level(atSecond: Int(elapsed.components.seconds)).clamped(to: levelRange)
    }

    private func programStatus(elapsed: Duration) -> ProgramStatus? {
        guard let programRun else { return nil }
        let c = elapsed.components
        let done = max(0, Double(c.seconds) + Double(c.attoseconds) / 1e18)
        let segment = programRun.segment(atSeconds: Int(done))
        let levels = programLevels.map { ($0 + programOffset).clamped(to: levelRange) }
        let next = ProgramStatus.nextChange(levels: levels, after: segment)
        let doneSeconds = Int(done.rounded(.down))
        return ProgramStatus(
            levels: levels, segment: segment,
            remainingSeconds: max(0, programRun.totalSeconds - doneSeconds),
            nextLevel: next?.level,
            secondsToNext: next.map { max(0, $0.segment * programRun.segmentSeconds - doneSeconds) },
            canLevelDown: canChangeLevel(by: -1), canLevelUp: canChangeLevel(by: 1))
    }

    private var currentPhase: PlannedPhase? {
        plannedPhases.indices.contains(phaseIndex) ? plannedPhases[phaseIndex] : nil
    }

    /// Starts interval phase `index` at the given workout time, shown distance and caller time.
    /// A phase level is applied (clamped; manual rowers ignore it, UC-01 AC5); a work phase
    /// restarts the auto-pause timer at its start.
    private mutating func enterPhase(_ index: Int, elapsed: Duration, distance: Int, at: Duration) {
        phaseIndex = index
        phaseStartElapsed = elapsed
        phaseStartDistance = distance
        let planned = plannedPhases[index]
        if let phaseLevel = planned.phase.level, kind != .manual {
            level = phaseLevel.clamped(to: levelRange)
        }
        if planned.isWork { lastStrokeIncreaseAt = at }
    }

    /// Distance phases end with the first reading at or past their length; the next phase
    /// starts at that reading (no overshoot carry-over).
    private mutating func checkDistancePhase(at: Duration) {
        guard let current = currentPhase, case .distance(let meters) = current.phase.length else { return }
        let distance = shownTotals.distanceMeters
        guard distance - phaseStartDistance >= meters else { return }
        if phaseIndex == plannedPhases.count - 1 {
            reachTarget(at: at)
        } else {
            enterPhase(phaseIndex + 1, elapsed: elapsed(at: at), distance: distance, at: at)
        }
    }

    private func intervalStatus(elapsed: Duration, distance: Int) -> IntervalStatus? {
        guard let current = currentPhase else { return nil }
        var remainingSeconds: Int?
        var remainingMeters: Int?
        let progress: Double
        switch current.phase.length {
        case .time(let seconds):
            let c = (elapsed - phaseStartElapsed).components
            let done = max(0, Double(c.seconds) + Double(c.attoseconds) / 1e18)
            remainingSeconds = max(0, seconds - Int(done.rounded(.down)))
            progress = min(1, done / Double(max(seconds, 1)))
        case .distance(let meters):
            let done = max(0, distance - phaseStartDistance)
            remainingMeters = max(0, meters - done)
            progress = min(1, Double(done) / Double(max(meters, 1)))
        }
        var countdown: Int?
        if !current.isWork, let remainingSeconds, (1...3).contains(remainingSeconds) {
            countdown = remainingSeconds
        }
        let nextIndex = phaseIndex + 1
        return IntervalStatus(
            phaseIndex: phaseIndex, isWork: current.isWork, repetition: current.repetition,
            repetitions: (plannedPhases.count + 1) / 2,
            remainingSeconds: remainingSeconds, remainingMeters: remainingMeters,
            progress: progress,
            next: plannedPhases.indices.contains(nextIndex) ? plannedPhases[nextIndex] : nil,
            countdown: countdown, strokeRate: current.phase.strokeRate)
    }

    /// Console start / pause buttons (UC-08 AC2): only changes count, and only when they
    /// differ from what the app sends (an echo of our own command is not a console action).
    private mutating func followConsole(_ reading: RowerReading, at: Duration) {
        guard let state = reading.consoleRunState, state != lastConsoleRunState else { return }
        lastConsoleRunState = state
        guard state != desired.runState else { return }
        switch (state, phase) {
        case (.running, .ready), (.running, .paused):
            enterRunning(at: at)
        case (.paused, .running), (.stopped, .running):
            pause(.console, at: at)
        case (.paused, .paused(.auto)), (.stopped, .paused(.auto)):
            // Console Pause while auto-paused (UC-08 AC2): the clock is already stopped.
            phase = .paused(.console)
        case (.paused, .paused(.user)), (.stopped, .paused(.user)):
            // The console paused itself during a soft user pause: a real console pause.
            phase = .paused(.console)
        default:
            break
        }
    }

    /// First stroke starts (UC-05 AC2); a stroke resumes auto- and connection-pauses
    /// (UC-08 AC3, UC-02 AC2); while running it restarts the auto-pause timer.
    private mutating func detectStroke(_ reading: RowerReading, at: Duration) {
        let strokes = reading.totals.strokes
        guard strokes > (lastStrokeTotal ?? strokes) else { return }
        lastStrokeTotal = strokes
        switch phase {
        case .ready, .paused(.auto), .paused(.connection):
            enterRunning(at: at)
        case .running:
            lastStrokeIncreaseAt = at
        case .paused(.user):
            if let userPausedAt, at - userPausedAt >= Self.userPauseGrace { enterRunning(at: at) }
        case .paused(.console), .ended:
            break
        }
    }

    /// Takes over a level set at the console (UC-07 AC4), except while the level is locked for a
    /// race. The console keeps its flag set for several frames, so only a new value is taken over
    /// (a repeat must not undo the user's − / + taps). The remembered value is cleared when the
    /// flag clears.
    private mutating func takeOverConsoleLevel(_ reading: RowerReading) {
        guard reading.levelChangedAtConsole else {
            lastConsoleLevel = nil
            return
        }
        guard let consoleLevel = reading.consoleLevel, consoleLevel != lastConsoleLevel else { return }
        lastConsoleLevel = consoleLevel
        // During a race the app keeps sending the reference level (UC-07 AC4 exception).
        if levelLocked { return }
        if programRun != nil {
            // The console shifts the whole profile (UC-07 AC4, UC-11 AC3).
            programOffset = (programOffset + consoleLevel - level).clamped(to: programOffsetRange)
            applyProgramLevel(segment: programSegment)
            return
        }
        level = consoleLevel.clamped(to: levelRange)
    }

    /// Distance, calorie and stroke targets (UC-06 AC3).
    private mutating func checkCounterTarget(at: Duration) {
        guard let target else { return }
        let totals = shownTotals
        let reached: Bool
        switch target {
        case .time, .program: return
        case .intervals: checkDistancePhase(at: at); return
        case .distance(let meters): reached = totals.distanceMeters >= meters
        case .calories(let kcal):
            let value = calorieSource == .estimate ? (calorieAccounting?.estimator.kcal ?? totals.calories) : totals.calories
            reached = value >= kcal
        case .strokes(let count): reached = totals.strokes >= count
        }
        if reached { reachTarget(at: at) }
    }

    private mutating func reachTarget(at: Duration) {
        stopClock(at: at)
        phase = .ended(.targetReached)
        result = makeResult(targetReached: true)
    }

    private func makeResult(targetReached: Bool) -> SessionResult {
        let totals = shownTotals
        return SessionResult(
            elapsed: accumulated, distanceMeters: totals.distanceMeters, strokes: totals.strokes,
            calories: totals.calories,
            averagePace: totals.distanceMeters > 0
                ? accumulated * 500 / totals.distanceMeters : nil,
            target: target, targetReached: targetReached,
            estimatedCalories: calorieAccounting.flatMap { $0.estimator.usedFormula ? $0.estimator.kcal : nil },
            calorieSource: calorieSource)
    }

    // MARK: - Calorie estimate (UC-31)

    private var selectedHeartRate: (bpm: Int, source: HeartRateSource)? {
        // The last reading's rower value is stale while the rower is disconnected (UC-03 AC5).
        let rower = connected && latest?.gripHeartRate != nil ? rowerHeartRate.value : nil
        return HeartRateSelection.select(strap: strapHeartRate, rower: rower)
    }

    /// The estimator advanced to every whole workout second up to `at`; `nil` without a profile.
    private func accountedEstimate(at: Duration) -> CalorieAccounting? {
        guard var accounting = calorieAccounting else { return nil }
        accounting.advance(toSecond: Int(elapsed(at: at).components.seconds),
                           heartRate: selectedHeartRate?.bpm, consoleCalories: shownTotals.calories)
        return accounting
    }

    private mutating func accountCalories(at: Duration) {
        if let accounting = accountedEstimate(at: at) { calorieAccounting = accounting }
    }

    private static func progressValues(
        _ target: SessionTarget, elapsed: Duration,
        totals: (distanceMeters: Int, calories: Int, strokes: Int)
    ) -> (value: Double, goal: Int) {
        switch target {
        case .time(let seconds):
            let c = elapsed.components
            return (Double(c.seconds) + Double(c.attoseconds) / 1e18, max(seconds, 1))
        case .distance(let meters): return (Double(totals.distanceMeters), max(meters, 1))
        case .calories(let kcal): return (Double(totals.calories), max(kcal, 1))
        case .strokes(let count): return (Double(totals.strokes), max(count, 1))
        case .program(let run):
            let c = elapsed.components
            return (Double(c.seconds) + Double(c.attoseconds) / 1e18, max(run.totalSeconds, 1))
        case .intervals: return (0, 1)  // not used: intervals report `IntervalStatus` instead
        }
    }
}

extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Per-second accounting of the heart rate estimate, shared by session and cooldown (UC-31 AC3, AC4).
struct CalorieAccounting: Equatable, Sendable {
    var estimator: CalorieEstimator
    private var seconds = 0
    private var consoleCalories = 0

    init(estimator: CalorieEstimator) {
        self.estimator = estimator
    }

    /// Adds every whole second crossed since the last accounted one with the current heart rate.
    /// The increase of the shown console calories goes to the last crossed second; it is kept
    /// until a second is crossed (pauses cross none, and their dropped increase is not in the
    /// shown value).
    mutating func advance(toSecond second: Int, heartRate: Int?, consoleCalories shown: Int) {
        guard second > seconds else { return }
        let increase = max(0, shown - consoleCalories)
        for s in (seconds + 1)...second {
            estimator.addSecond(heartRate: heartRate, consoleIncrease: s == second ? increase : 0)
        }
        seconds = second
        consoleCalories = shown
    }
}
