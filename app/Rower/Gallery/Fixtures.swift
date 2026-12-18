#if DEBUG
import Foundation
import RowerKit

/// Fixed, deterministic values shared by previews and the state gallery.
enum Fixtures {
    /// 2026-01-01 08:00 UTC
    static let referenceDate = Date(timeIntervalSince1970: 1_767_254_400)
    static let deviceName = "Cardiofit R40"
    static let longDeviceName = String(repeating: "Cardiofit R40 ", count: 5).prefix(60).description
    static let demoName = "Demo rower"

    /// A backup of about 300 workouts (S09 C6 gallery).
    static let backupInfo = BackupInfo(createdAt: referenceDate, workouts: 312, samples: 298, plans: 4,
                                       settings: 14, bytes: 38_400_000)
    static let backupExport = BackupService.Export(
        url: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rower-backup-2026-01-01-0900.json"),
        info: backupInfo)

    static let discoveredRowers: [DiscoveredRower] = [
        DiscoveredRower(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Cardiofit", signal: .strong),
        DiscoveredRower(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Cardiofit", signal: .medium),
        DiscoveredRower(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Cardiofit", signal: .weak),
    ]

    /// A filled profile; with `profileYear` the age is 46 and HRmax 174.
    static let profileYear = 2026
    static let profile = Profile(birthYear: 1980, weightKg: 82, maxHROverride: nil, restingHR: 58, sex: .male)

    static let strapName = "Polar H10 A1B2C3D4"

    /// Three straps; the last one advertises no name.
    static let discoveredStraps: [DiscoveredStrap] = [
        DiscoveredStrap(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!, name: strapName, signal: nil),
        DiscoveredStrap(id: UUID(uuidString: "00000000-0000-0000-0000-000000000014")!, name: "Polar H10 7E3A1B22", signal: .strong),
        DiscoveredStrap(id: UUID(uuidString: "00000000-0000-0000-0000-000000000012")!, name: "HRM-Dual:123456", signal: .medium),
        DiscoveredStrap(id: UUID(uuidString: "00000000-0000-0000-0000-000000000013")!, name: BLEHeartRateStrap.fallbackName, signal: .weak),
    ]

    static func snapshot(
        phase: SessionPhase = .running, elapsed: Duration = .seconds(754), distance: Int = 2_480,
        strokes: Int = 312, calories: Int = 96, strokeRate: Int? = 24, heartRate: Int? = 132,
        pace: Duration? = .seconds(125), level: Int = 9, target: SessionTarget? = nil,
        progress: Double? = nil, remaining: Int? = nil, interval: IntervalStatus? = nil,
        program: ProgramStatus? = nil
    ) -> SessionSnapshot {
        SessionSnapshot(
            phase: phase, elapsed: elapsed, distanceMeters: distance, strokes: strokes,
            calories: calories, strokeRate: strokeRate, heartRate: heartRate, pace: pace,
            level: level, target: target, targetProgress: progress, targetRemaining: remaining,
            interval: interval, program: program)
    }

    // MARK: Interval and program sessions (S06)

    /// 8 × 1:00 / 1:00 and 6 × 500 m / 1:30.
    static let timedIntervals = IntervalWorkout.presets[0]
    static let distanceIntervalPreset = IntervalWorkout.presets[3]

    /// Third work phase of 8 × 1:00 / 1:00, 0:42 left.
    static let intervalWork = IntervalStatus(
        phaseIndex: 4, isWork: true, repetition: 3, repetitions: 8, remainingSeconds: 42,
        remainingMeters: nil, progress: 18.0 / 60, next: timedIntervals.phases[5], countdown: nil, strokeRate: nil)

    /// Third rest phase of 8 × 1:00 / 1:00 in its countdown (2 s left).
    static let intervalRestCountdown = IntervalStatus(
        phaseIndex: 5, isWork: false, repetition: 3, repetitions: 8, remainingSeconds: 2,
        remainingMeters: nil, progress: 58.0 / 60, next: timedIntervals.phases[6], countdown: 2, strokeRate: nil)

    /// Last work phase of 6 × 500 m / 1:30, 180 m left.
    static let intervalLastWork = IntervalStatus(
        phaseIndex: 10, isWork: true, repetition: 6, repetitions: 6, remainingSeconds: nil,
        remainingMeters: 180, progress: 320.0 / 500, next: nil, countdown: nil, strokeRate: nil)

    static func intervalSnapshot(_ status: IntervalStatus, level: Int = 9) -> SessionSnapshot {
        let workout = status.repetitions == 6 ? distanceIntervalPreset : timedIntervals
        return snapshot(level: level, target: .intervals(workout), interval: status)
    }

    /// Rising tide, 15 min, highest level 12 on 1…24.
    static let programRun = ProgramRun(programID: 0, minutes: 15, peakLevel: 12)
    private static let programLevels = ResistanceProgram.classic[0].levels(peak: 12, range: 1...24)

    /// Segment 10 of 20 (7:07 done, level 5 → 7 in 0:23), offset 0: − is at its bound.
    static let programStatus = ProgramStatus(
        levels: programLevels, segment: 9, remainingSeconds: 900 - 427,
        nextLevel: ProgramStatus.nextChange(levels: programLevels, after: 9)?.level,
        secondsToNext: 23, canLevelDown: false, canLevelUp: true)

    /// Last segment at the maximum offset (+12): + is disabled (UC-07 AC5).
    static let programLastSegment = ProgramStatus(
        levels: programLevels.map { $0 + 12 }, segment: 19, remainingSeconds: 23, nextLevel: nil,
        secondsToNext: nil, canLevelDown: true, canLevelUp: false)

    /// Position in segments of `status` in `programRun` (e.g. 9.49 for `programStatus`).
    static func programPosition(_ status: ProgramStatus) -> Double {
        programRun.position(elapsedSeconds: Double(programRun.totalSeconds - status.remainingSeconds))
    }

    static func programSnapshot(_ status: ProgramStatus) -> SessionSnapshot {
        let elapsed = programRun.totalSeconds - status.remainingSeconds
        return snapshot(elapsed: .seconds(elapsed), level: status.levels[status.segment], target: .program(programRun),
                        progress: Double(elapsed) / Double(programRun.totalSeconds),
                        remaining: status.remainingSeconds, program: status)
    }

    @MainActor static func live(_ snapshot: SessionSnapshot, connectionLost: Bool = false,
                                kind: RowerKind = .motorised, isDemo: Bool = false,
                                hero: LiveMetric = .distance, heartRateZone: Int? = nil,
                                heartRateSource: HeartRateSource? = nil) -> LiveModel {
        LiveModel(snapshot: snapshot, connectionLost: connectionLost, kind: kind, isDemo: isDemo,
                  heartRateZone: heartRateZone, heartRateSource: heartRateSource, hero: hero)
    }

    /// A 2,000 m race against a ghost.
    @MainActor static func ghostLive(lead: Int, own: Double, ghost: Double) -> LiveModel {
        var model = live(ghostSnapshot(own: own))
        model.ghost = ghostStatus(lead: lead, own: own, ghost: ghost)
        return model
    }

    /// A 2,000 m race against a saved workout on level 10: the level is locked (UC-14 AC5).
    @MainActor static func raceLockedLive() -> LiveModel {
        var snapshot = ghostSnapshot(own: 0.4)
        snapshot.level = 10
        snapshot.levelLocked = true
        var model = live(snapshot)
        model.ghost = ghostStatus(lead: -8, own: 0.4, ghost: 0.42)
        return model
    }

    static func ghostSnapshot(own: Double) -> SessionSnapshot {
        snapshot(elapsed: .seconds(Int(own * 480)), distance: Int(own * 2_000), target: .distance(meters: 2_000),
                 progress: own, remaining: 2_000 - Int(own * 2_000))
    }

    static func ghostStatus(lead: Int, own: Double, ghost: Double) -> GhostStatus {
        GhostStatus(lead: lead, ownFraction: own, ghostFraction: ghost, ghostMeters: Int(ghost * 2_000))
    }

    /// Zones for HRmax 190 (95 / 114 / 133 / 152 / 171 bpm).
    static let zones = HeartRateZones(maxHR: 190)

    static func summary(target: SessionTarget? = nil, reached: Bool = false, heartRate: Bool = true) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!, startDate: referenceDate,
            target: target, targetReached: reached, elapsed: .seconds(1_834), distanceMeters: 6_420,
            strokes: 802, calories: 310, averagePace: .seconds(143), averageSPM: 23, maxSPM: 31,
            averageHR: heartRate ? 138 : nil, maxHR: heartRate ? 171 : nil)
    }

    static func extremeSummary() -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!, startDate: referenceDate,
            target: .distance(meters: 99_999), targetReached: true,
            elapsed: .seconds(99 * 3_600 + 59 * 60 + 59), distanceMeters: 99_999,
            strokes: 99_999, calories: 9_999, averagePace: .seconds(599), averageSPM: 60, maxSPM: 99,
            averageHR: 199, maxHR: 250)
    }

    // MARK: Calorie estimate (S09b)

    /// A 300 kcal target on the estimate: 342 kcal estimated, 310 counted by the console; the cooldown
    /// part has 31 estimated against 26.
    static func calorieSummary(estimate: Bool, cooldown: Bool = false,
                               source: CalorieSource? = .estimate, number: Int = 1,
                               daysAgo: Int = 0) -> WorkoutSummary {
        var summary = Self.summary(target: .calories(300), reached: true)
        summary.id = UUID(uuidString: "00000000-0000-0000-0000-0000000000B\(number)")!
        summary.startDate = referenceDate.addingTimeInterval(-Double(daysAgo) * 86_400)
        summary.calorieSource = source
        if estimate { summary.estimatedCalories = 342 }
        if cooldown {
            summary.cooldown = CooldownSummary(elapsed: .seconds(250), distanceMeters: 720, strokes: 100,
                                               calories: 26, estimatedCalories: estimate ? 31 : nil)
        }
        return summary
    }

    /// Two 300 kcal bests of the same level, one per source, plus a console workout (Decision 7).
    static func statisticsCalorieSummaries() -> [WorkoutSummary] {
        func make(_ n: Int, estimate: Bool, seconds: Int, daysAgo: Int) -> WorkoutSummary {
            var s = calorieSummary(estimate: estimate, source: estimate ? .estimate : .console, number: n, daysAgo: daysAgo)
            s.elapsed = .seconds(seconds)
            s.startDate = statisticsNow.addingTimeInterval(-Double(daysAgo) * 86_400)
            return s
        }
        return [make(1, estimate: true, seconds: 1_200, daysAgo: 0), make(2, estimate: false, seconds: 1_500, daysAgo: 1),
                make(3, estimate: true, seconds: 1_260, daysAgo: 2)]
    }

    static func statisticsCalorieLevels(_ summaries: [WorkoutSummary]) -> [UUID: Int] {
        Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, 8) })
    }

    /// Calorie target at 150 of 300 kcal on the estimate (the console counted 134).
    @MainActor static func calorieLive() -> LiveModel {
        var snapshot = Self.snapshot(calories: 134, target: .calories(300), progress: 0.5, remaining: 150)
        snapshot.estimatedCalories = 150
        snapshot.calorieSource = .estimate
        return live(snapshot, hero: .calories)
    }

    // MARK: Cooldown (S09e)

    /// A 2,000 m result on level 10 (7:52, 26 spm, 158 bpm average) at "Target reached".
    static func targetReachedResult(target: SessionTarget? = .distance(meters: 2_000)) -> WorkoutSummary {
        var result = WorkoutSummary(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!, startDate: referenceDate, target: target,
            targetReached: true, elapsed: .seconds(472), distanceMeters: 2_000, strokes: 206, calories: 118,
            averagePace: .seconds(118), averageSPM: 26, maxSPM: 31, averageHR: 158, maxHR: 171)
        if case .time = target {
            result.elapsed = .seconds(600)
            result.distanceMeters = 2_410
        }
        if case .intervals = target { result.elapsed = .seconds(960) }
        return result
    }

    /// The cooldown offer: preset level 5 below the end level 10.
    @MainActor static func cooldownOffer(target: SessionTarget? = .distance(meters: 2_000),
                                         kind: RowerKind = .motorised) -> LiveModel {
        let result = targetReachedResult(target: target)
        let title = target.map(CooldownRules.title(for:)) ?? .targetReached
        let snapshot = SessionSnapshot(
            phase: .ended(.targetReached), elapsed: result.elapsed, distanceMeters: result.distanceMeters,
            strokes: result.strokes, calories: result.calories, strokeRate: nil, heartRate: nil,
            pace: result.averagePace, level: 5, target: target, targetProgress: 1, targetRemaining: 0)
        var model = live(snapshot, kind: kind)
        model.cooldown = .offer(title: title, result: result, level: 5, bounds: 1...9, endLevel: 10)
        return model
    }

    /// The running cooldown (1:23, 240 m) or, with `waiting`, before the first stroke.
    @MainActor static func cooldownActive(waiting: Bool = false, kind: RowerKind = .motorised) -> LiveModel {
        let snapshot = waiting
            ? self.snapshot(phase: .ready, elapsed: .zero, distance: 0, strokes: 0, calories: 0, strokeRate: nil,
                            heartRate: 131, pace: nil, level: 5)
            : self.snapshot(elapsed: .seconds(83), distance: 240, strokes: 48, calories: 9, strokeRate: 20,
                            heartRate: 131, pace: .seconds(139), level: 5)
        var model = live(snapshot, kind: kind)
        model.cooldown = .active(snapshot: snapshot, bounds: 1...9)
        return model
    }

    /// 4:10, 720 m.
    static let cooldownSummary = CooldownSummary(elapsed: .seconds(250), distanceMeters: 720, strokes: 100, calories: 26)

    /// Cooldown samples on levels 5 to 7 with the heart rate falling from 164 to 118.
    static func cooldownSamples(heartRate: Bool = true) -> [WorkoutSample] {
        (1...250).map { t in
            WorkoutSample(t: t, distance: t * 720 / 250, strokes: t * 100 / 250, calories: t * 26 / 250, spm: 20,
                          hr: heartRate ? 164 - (t - 1) * 46 / 249 : nil, level: t < 100 ? 5 : t < 180 ? 6 : 7,
                          pace: 170)
        }
    }

    /// The summary of the example workout with a cooldown.
    static func summaryWithCooldown() -> WorkoutSummary {
        var summary = detail().summary
        summary.cooldown = cooldownSummary
        return summary
    }

    /// "Now" of the generated example workouts.
    private static let exampleNow = referenceDate.addingTimeInterval(2 * 86_400)
    /// The demo examples, generated once per process: resolving one gallery state builds the
    /// fixtures of every state, and each generation takes tens of milliseconds (S09 C8).
    private static let exampleWorkouts = DemoWorkoutGenerator.examples(now: exampleNow)
    /// The 2-hour workout of the bulk generator, generated once per process.
    private static let twoHourWorkout = DemoWorkoutGenerator.bulk(
        count: 4, now: referenceDate.addingTimeInterval(5 * 86_400))[3]

    /// A 5,000 m example workout with samples (pace unknown for the first seconds). Variants for
    /// the detail gallery states.
    static func detail(paceGap: Bool = false, heartRate: Bool = true, level: Bool = true,
                       twoHours: Bool = false, flatPace: Bool = false) -> DemoWorkoutGenerator.Workout {
        var workout = twoHours ? twoHourWorkout : exampleWorkouts[5]
        if paceGap {
            // A pause: no pace for 40 s in the middle.
            let middle = workout.samples.count / 2
            for i in middle..<min(middle + 40, workout.samples.count) { workout.samples[i].pace = nil }
        }
        if flatPace {
            // Constant pace drifting slowly within +-0.3 s (a per-second zigzag would draw a solid band).
            for i in workout.samples.indices where workout.samples[i].pace != nil {
                workout.samples[i].pace = 156.5 + 0.3 * sin(Double(i) / 20)
            }
        }
        if !heartRate {
            for i in workout.samples.indices { workout.samples[i].hr = nil }
            workout.summary.averageHR = nil
            workout.summary.maxHR = nil
        }
        if !level {
            for i in workout.samples.indices { workout.samples[i].level = nil }
        }
        return workout
    }

    /// The 8 × 1:00 / 1:00 interval example with phases in its samples.
    /// An example workout that qualifies as a ghost (reached time or distance target).
    static func raceDetail() -> DemoWorkoutGenerator.Workout {
        let examples = exampleWorkouts
        return examples.first { !GhostReferences.candidates([$0.summary]).isEmpty } ?? examples[0]
    }

    static func intervalDetail() -> DemoWorkoutGenerator.Workout {
        exampleWorkouts.first { WorkoutType.of($0.summary.target) == .intervals }!
    }

    /// The 15 min Rising tide example.
    static func programDetail() -> DemoWorkoutGenerator.Workout {
        exampleWorkouts.first { WorkoutType.of($0.summary.target) == .program }!
    }

    /// The ten recent example workouts (three weeks); the generator's two-year history is left out.
    private static func recentExamples(now: Date) -> [WorkoutSummary] {
        let examples = now == exampleNow ? exampleWorkouts : DemoWorkoutGenerator.examples(now: now)
        return examples.prefix(10).map(\.summary)
    }

    /// Ten example workouts over three weeks, grouped by week.
    static func historySections(types: WorkoutType = .all) -> [HistorySection] {
        let now = referenceDate.addingTimeInterval(2 * 86_400)
        let summaries = recentExamples(now: now)
            .filter { types == .all || WorkoutType.of($0.target) == types }
        return HistorySection.group(summaries)
    }

    // MARK: Statistics

    /// "Now" of the statistics states.
    static let statisticsNow = referenceDate.addingTimeInterval(2 * 86_400)

    private static func statisticsID(_ n: Int) -> UUID {
        UUID(uuid: (0, UInt8(n), 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 9))
    }

    /// Levels of the statistics workouts: every counting workout on 10, one 2,000 m on 8, so
    /// 2,000 m has two levels and level 10 a progression of three.
    static func statisticsLevels() -> [UUID: Int] {
        var levels: [UUID: Int] = [:]
        for summary in statisticsSummaries() where BestKey.counts(summary.target) { levels[summary.id] = 10 }
        levels[statisticsID(6)] = 8
        return levels
    }

    /// The ten examples plus older reached 2,000 m and 30 min workouts, so the progression lists
    /// have several entries and the year chart several bars.
    static func statisticsSummaries(withBests: Bool = true) -> [WorkoutSummary] {
        let examples = recentExamples(now: statisticsNow)
        guard withBests else { return examples.filter { $0.target == nil || !$0.targetReached } }
        func reached(_ n: Int, target: SessionTarget, daysAgo: Int, seconds: Int, meters: Int) -> WorkoutSummary {
            WorkoutSummary(
                id: statisticsID(n),
                startDate: statisticsNow.addingTimeInterval(-Double(daysAgo) * 86_400), target: target,
                targetReached: true, elapsed: .seconds(seconds), distanceMeters: meters, strokes: seconds / 2,
                calories: seconds / 6, averagePace: .seconds(Double(seconds) * 500 / Double(meters)),
                averageSPM: 24, maxSPM: 30, averageHR: nil, maxHR: nil)
        }
        return examples + [
            reached(1, target: .distance(meters: 2_000), daysAgo: 40, seconds: 505, meters: 2_000),
            reached(2, target: .distance(meters: 2_000), daysAgo: 100, seconds: 520, meters: 2_000),
            reached(3, target: .distance(meters: 2_000), daysAgo: 200, seconds: 560, meters: 2_000),
            reached(6, target: .distance(meters: 2_000), daysAgo: 150, seconds: 545, meters: 2_000),
            reached(4, target: .time(seconds: 1_800), daysAgo: 70, seconds: 1_800, meters: 7_512),
            reached(5, target: .distance(meters: 21_097), daysAgo: 400, seconds: 5_700, meters: 21_097),
        ]
    }

    /// The page of the period containing `date` (default: the current one).
    static func statisticsPage(_ period: StatsPeriod, containing date: Date? = nil,
                               withBests: Bool = true) -> PeriodPage? {
        PeriodTotals.page(statisticsSummaries(withBests: withBests), period: period,
                          containing: date ?? statisticsNow, now: statisticsNow, calendar: .current)
    }

    static func statisticsBests() -> [PersonalBest] { PersonalBests.compute(statisticsSummaries(), levels: statisticsLevels()) }

    /// Id of the 2,000 m level-10 best of the picker's Personal best list.
    static func pickerBestID() -> UUID {
        GhostReferences.bests(in: statisticsSummaries(), levels: statisticsLevels())
            .first { $0.key == BestKey(target: .distance(meters: 2_000), level: 10) }!.best.id
    }

    /// The 2,000 m personal best with its progression.
    static func progressionBest() -> PersonalBest {
        statisticsBests().first { $0.key == BestKey(target: .distance(meters: 2000), level: 10) }!
    }

    /// Own interval workouts of the gallery: timed with levels, and by distance with a name.
    static let savedIntervals: [IntervalWorkout] = [
        IntervalWorkout(id: UUID(uuidString: "00000000-0000-0000-0002-000000000001")!, name: "Sprints",
                        repetitions: 3, work: IntervalPhase(length: .time(seconds: 60), level: 14),
                        rest: IntervalPhase(length: .time(seconds: 30), level: 4)),
        IntervalWorkout(id: UUID(uuidString: "00000000-0000-0000-0002-000000000002")!, name: "",
                        repetitions: 5, work: IntervalPhase(length: .distance(meters: 1_000)),
                        rest: IntervalPhase(length: .time(seconds: 120))),
    ]

    /// Work by distance, levels and stroke rate set on the work phase.
    static let distanceIntervals = IntervalWorkout(
        id: UUID(uuidString: "00000000-0000-0000-0002-000000000003")!, name: "Long pieces", repetitions: 4,
        work: IntervalPhase(length: .distance(meters: 1_500), level: 12, strokeRate: 22),
        rest: IntervalPhase(length: .time(seconds: 120), level: 4))

    static let recentTargets: [SessionTarget] = [.distance(meters: 2_000), .time(seconds: 1_200), .calories(100)]

    @MainActor static func home(_ connection: ConnectionState, kind: RowerKind = .motorised,
                                deviceInfoReceived: Bool = true, isDemo: Bool = false,
                                showDemoOnHome: Bool = true, weeklyGoal: WeeklyGoalHome = .hidden, bluetoothDeferred: Bool = false,
                                supportAddress: String? = nil) -> HomeModel {
        var canRow = false
        if case .connected = connection { canRow = true }
        return HomeModel(connection: connection, kind: kind, deviceInfoReceived: deviceInfoReceived, isDemo: isDemo,
                         showDemoOnHome: showDemoOnHome, bluetoothDeferred: bluetoothDeferred, canRow: canRow, weeklyGoal: weeklyGoal,
                         supportAddress: supportAddress, appVersion: "0.1.0")
    }

    /// Placeholder contact address of the *Device not supported* mail link.
    static let contactAddress = "you@example.com"

    static let goalProgress = WeeklyGoalHome.ring(
        progress: WeeklyProgress(value: 12.4, goal: 20), goal: .distance(km: 20), streak: 3, longest: 5)
    static let goalMet = WeeklyGoalHome.ring(
        progress: WeeklyProgress(value: 21.2, goal: 20), goal: .distance(km: 20), streak: 4, longest: 5)
}
#endif

#if DEBUG
/// Device snapshots with static values for previews and the gallery (S02 Decision 27).
enum PreviewRower {
    private static func make(deviceInfo: DeviceInfo? = .fallback, reading: RowerReading? = nil,
                             lastCommand: [UInt8]? = nil, frameLog: [FrameLogEntry] = []) -> RowerDeviceState {
        RowerDeviceState(connection: .connected(name: Fixtures.deviceName), deviceInfo: deviceInfo,
                         reading: reading, desired: DesiredState(runState: .running, level: 9),
                         lastCommand: lastCommand, frameLog: frameLog)
    }

    private static func totals(distance: [Int], calories: [Int], strokes: [Int]) -> CounterAccumulator {
        var t = CounterAccumulator()
        for i in distance.indices {
            t.add(distanceMeters: distance[i], calories: calories[i], strokeCount: strokes[i])
        }
        return t
    }

    private static let runningCommand = RowerCommand(runState: .running, level: 9).bytes
    private static let manualCommand = RowerCommand(runState: .running, level: 9, kind: .manual).bytes
    /// Stroke-rate status: 24 spm, 64 x 10 m, 38 kcal, rower HR 132, console running, level 9.
    private static let status: [UInt8] = {
        let body: [UInt8] = [0x20, 0x30, 0x00, 0x24, 0x00, 0x64, 0x00, 0x38, 0x84, 0x81, 0x09]
        return body + [Checksum.compute(body)]
    }()

    private static func log(command: [UInt8], summary: String) -> [FrameLogEntry] {
        [
            FrameLogEntry(id: 3, at: .milliseconds(12_004), direction: .sent, bytes: command, summary: summary),
            FrameLogEntry(id: 2, at: .milliseconds(11_950), direction: .received, bytes: status,
                          summary: "status spm 24 dist 64 kcal 38 hr 132 mode 1 lvlChg 0 state running level 9"),
            FrameLogEntry(id: 1, at: .milliseconds(10_950), direction: .received, bytes: [0x01, 0x02, 0x03], summary: "unknown"),
        ]
    }

    private static let motorisedReading = RowerReading(
        strokeRate: 24, strokeCount: 120, distanceMeters: 640, calories: 38, gripHeartRate: 132,
        consoleRunState: .running, consoleLevel: 9, levelChangedAtConsole: false, receivedAt: .seconds(12),
        totals: totals(distance: [640], calories: [38], strokes: [120]))

    static var motorised: RowerDeviceState {
        make(reading: motorisedReading, lastCommand: runningCommand,
                     frameLog: log(command: runningCommand, summary: "command running level 9"))
    }

    static var manual: RowerDeviceState {
        make(
            deviceInfo: DeviceInfo(isMetric: true, kind: .manual, typeCode: 0x56, levelRange: 1...24),
            reading: motorisedReading, lastCommand: manualCommand,
            frameLog: log(command: manualCommand, summary: "command running level 9"))
    }

    static var afterCounterReset: RowerDeviceState {
        var reading = motorisedReading
        reading.distanceMeters = 12
        reading.calories = 1
        reading.strokeCount = 5
        reading.totals = totals(distance: [640, 12], calories: [38, 1], strokes: [120, 5])
        return make(reading: reading, lastCommand: runningCommand,
                    frameLog: log(command: runningCommand, summary: "command running level 9"))
    }

    static var noData: RowerDeviceState {
        var rower = make(deviceInfo: nil)
        rower.connection = .connecting(name: Fixtures.deviceName)
        return rower
    }
}
#endif
