import Foundation
import Testing
@testable import RowerKit

private struct Console {
    var counters = CounterAccumulator()
    var distance = 0
    var calories = 0
    var strokes = 0
    var level: Int?
    var levelFlag = false

    mutating func reading() -> RowerReading {
        counters.add(distanceMeters: distance, calories: calories, strokeCount: strokes)
        return RowerReading(strokeRate: 20, strokeCount: strokes, distanceMeters: distance,
                            calories: calories, consoleLevel: level, levelChangedAtConsole: levelFlag,
                            totals: counters)
    }

    mutating func stroke() -> RowerReading {
        strokes += 1
        distance += 10
        calories += 1
        return reading()
    }
}

private func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

private extension CooldownSession {
    mutating func feed(_ reading: RowerReading?, connected: Bool = true, strap: Int? = nil, at: Duration) {
        var reading = reading
        if reading?.receivedAt == .zero { reading?.receivedAt = at }
        update(reading: reading, connected: connected, kind: kind, strapHeartRate: strap, at: at)
    }
}

private func session(level: Int = 5, range: ClosedRange<Int> = 1...9, kind: RowerKind = .motorised) -> CooldownSession {
    CooldownSession(level: level, range: range, kind: kind, at: .zero)
}

struct CooldownTests {
    // MARK: Rules

    @Test func offeredOnlyAfterReachedTarget() {
        #expect(CooldownRules.offered(endReason: .targetReached, target: .distance(meters: 500)))
        #expect(CooldownRules.offered(endReason: .targetReached, target: .program(ProgramRun(programID: 1, minutes: 20, peakLevel: 5))))
        #expect(!CooldownRules.offered(endReason: .user, target: .distance(meters: 500)))
        #expect(!CooldownRules.offered(endReason: .targetReached, target: nil))
        #expect(CooldownRules.offered(endReason: .targetReached, target: .intervals(IntervalWorkout.presets[0])))
        #expect(!CooldownRules.offered(endReason: .user, target: .intervals(IntervalWorkout.presets[0])))
        #expect(!CooldownRules.offered(endReason: .user, target: nil))
    }

    @Test func titles() {
        #expect(CooldownRules.title(for: .time(seconds: 60)) == .targetReached)
        #expect(CooldownRules.title(for: .distance(meters: 60)) == .targetReached)
        #expect(CooldownRules.title(for: .calories(60)) == .targetReached)
        #expect(CooldownRules.title(for: .strokes(60)) == .targetReached)
        #expect(CooldownRules.title(for: .program(ProgramRun(programID: 1, minutes: 20, peakLevel: 5))) == .workoutComplete)
        #expect(CooldownRules.title(for: .intervals(IntervalWorkout.presets[0])) == .workoutComplete)
    }

    // MARK: Level

    @Test func boundsAndPreset() {
        #expect(CooldownLevel.bounds(endLevel: 10, range: 1...24) == 1...9)
        #expect(CooldownLevel.bounds(endLevel: 1, range: 1...24) == 1...1)
        #expect(CooldownLevel.bounds(endLevel: 30, range: 1...24) == 1...24)
        #expect(CooldownLevel.preset(last: nil, endLevel: 10, range: 1...24) == 5)
        #expect(CooldownLevel.preset(last: nil, endLevel: 1, range: 1...24) == 1)
        #expect(CooldownLevel.preset(last: 12, endLevel: 10, range: 1...24) == 9)
        #expect(CooldownLevel.preset(last: 3, endLevel: 10, range: 1...24) == 3)
        // 16-level device: bounds follow the device range.
        #expect(CooldownLevel.bounds(endLevel: 16, range: 1...16) == 1...15)
        #expect(CooldownLevel.preset(last: nil, endLevel: 16, range: 1...16) == 8)
        #expect(CooldownLevel.preset(last: 20, endLevel: 16, range: 1...16) == 15)
        #expect(CooldownLevel.preset(last: 3, endLevel: 1, range: 1...16) == 1)
    }

    @Test func changeLevelStaysInBounds() {
        var c = session(level: 9, range: 1...9)
        #expect(!c.canChangeLevel(by: 1))
        c.changeLevel(by: 1)
        #expect(c.level == 9)
        c.changeLevel(by: -1)
        #expect(c.level == 8)
        var low = session(level: 1, range: 1...9)
        #expect(!low.canChangeLevel(by: -1))
        low.changeLevel(by: -1)
        #expect(low.level == 1)
    }

    @Test func manualRowerHasNoLevelChange() {
        var c = session(kind: .manual)
        #expect(!c.canChangeLevel(by: 1))
        c.changeLevel(by: 1)
        #expect(c.level == 5)
    }

    @Test func consoleLevelIsTakenOverClamped() {
        var console = Console()
        var c = session(level: 5, range: 1...9)
        c.feed(console.reading(), at: s(0))
        console.level = 20
        console.levelFlag = true
        c.feed(console.reading(), at: s(1))
        #expect(c.level == 9)
        console.level = 3
        c.feed(console.reading(), at: s(2))
        #expect(c.level == 3)
    }

    // MARK: Phases and clock

    @Test func waitsForFirstStrokeAndAbsorbsJumpInBaseline() {
        var console = Console(distance: 500, calories: 30, strokes: 200)
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.reading(), at: s(5))
        #expect(c.phase == .waitingForStroke)
        #expect(c.elapsed(at: s(5)) == .zero)
        #expect(c.summary(at: s(5)) == nil)
        c.feed(console.stroke(), at: s(6))
        #expect(c.phase == .running)
        #expect(c.elapsed(at: s(8)) == .seconds(2))
        let summary = c.summary(at: s(8))
        #expect(summary == CooldownSummary(elapsed: .seconds(2), distanceMeters: 10, strokes: 1, calories: 1))
    }

    @Test func firstReadingIsBaselineEvenWithStrokesInIt() {
        var console = Console(distance: 500, strokes: 200)
        var c = session()
        console.strokes = 210  // counted by the paused console before our first reading
        c.feed(console.reading(), at: s(3))
        #expect(c.phase == .waitingForStroke)
        #expect(c.snapshot(at: s(3)).strokes == 0)
    }

    @Test func idleTenSecondsEndsAtLastStroke() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(console.stroke(), at: s(4))
        c.feed(nil, at: s(10))
        #expect(c.phase == .running)
        c.feed(nil, at: s(13.9))
        #expect(c.phase == .running)
        c.feed(nil, at: s(14))
        #expect(c.phase == .ended)
        #expect(c.elapsed(at: s(20)) == .seconds(3))
        #expect(c.summary(at: s(20))?.elapsed == .seconds(3))
        #expect(c.summary(at: s(20))?.strokes == 2)
        #expect(c.desired == DesiredState(runState: .paused, level: 5))
    }

    @Test func lateStrokeAfterGapDoesNotRevive() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(console.stroke(), at: s(20))
        #expect(c.phase == .ended)
        #expect(c.summary(at: s(20))?.strokes == 1)
        #expect(c.elapsed(at: s(20)) == .zero)
    }

    @Test func connectionLossEndsViaTick() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(nil, connected: false, at: s(5))
        #expect(c.phase == .running)
        c.feed(nil, connected: false, at: s(11))
        #expect(c.phase == .ended)
    }

    @Test func finishBeforeFirstStrokeLeavesNoCooldown() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.finish(at: s(4))
        #expect(c.phase == .ended)
        #expect(c.summary(at: s(4)) == nil)
        #expect(c.desired.runState == .paused)
    }

    @Test func finishFreezesValues() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(console.stroke(), at: s(2))
        c.finish(at: s(5))
        c.feed(console.stroke(), at: s(6))
        #expect(c.summary(at: s(9)) == CooldownSummary(elapsed: .seconds(4), distanceMeters: 20, strokes: 2, calories: 2))
    }

    @Test func desiredRunsAtCooldownLevel() {
        var c = session(level: 6)
        #expect(c.desired == DesiredState(runState: .running, level: 6))
        c.changeLevel(by: -1)
        #expect(c.desired == DesiredState(runState: .running, level: 5))
    }

    @Test func snapshotCarriesLevelHeartRateAndRecorderSamples() {
        var console = Console()
        var c = session(level: 4)
        var recorder = WorkoutRecorder()
        c.feed(console.reading(), strap: 130, at: s(0))
        for t in 1...5 {
            c.feed(console.stroke(), strap: 130, at: s(Double(t)))
            recorder.record(c.snapshot(at: s(Double(t))), kind: .motorised)
        }
        #expect(recorder.samples.map(\.t) == [1, 2, 3, 4])
        #expect(recorder.samples.last?.level == 4)
        #expect(recorder.samples.last?.hr == 130)
        #expect(recorder.samples.last?.distance == 50)
        #expect(c.snapshot(at: s(5)).phase == .running)
    }

    @Test func recorderTrimDropsIdleSeconds() {
        var recorder = WorkoutRecorder()
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(console.stroke(), at: s(3))
        for t in 4...13 {
            c.feed(nil, at: s(Double(t)))
            recorder.record(c.snapshot(at: s(Double(t))), kind: .motorised)
        }
        #expect(c.phase == .ended)
        let seconds = Int(c.elapsed(at: s(13)).components.seconds)
        recorder.trim(toSecond: seconds)
        recorder.finish(c.snapshot(at: s(13)), kind: .motorised)
        #expect(recorder.samples.map(\.t) == [1, 2])
    }

    @Test func counterResetDuringCooldownKeepsCounting() {
        var console = Console(distance: 2000, calories: 100, strokes: 300)
        var c = session()
        c.feed(console.reading(), at: s(0))
        c.feed(console.stroke(), at: s(1))
        c.feed(console.stroke(), at: s(2))
        // The console resets its counters (e.g. on paused -> running).
        console.distance = 0
        console.calories = 0
        console.strokes = 0
        c.feed(console.stroke(), at: s(3))
        c.feed(console.stroke(), at: s(4))
        #expect(c.phase == .running)
        let summary = c.summary(at: s(4))
        #expect(summary == CooldownSummary(elapsed: .seconds(3), distanceMeters: 40, strokes: 4, calories: 4))
    }

    @Test func snapshotsCarryStrokeRateAndPaceWhileRowing() {
        var console = Console()
        var c = session()
        c.feed(console.reading(), at: s(0))
        for t in stride(from: 1, through: 30, by: 3) {
            c.feed(console.stroke(), at: s(Double(t)))
        }
        let snapshot = c.snapshot(at: s(28))
        #expect(snapshot.strokeRate == 20)
        #expect(snapshot.pace != nil)
        c.strokeRateSource = .consoleSmoothed
        #expect(c.snapshot(at: s(28)).strokeRate == 20)
    }

    /// The estimate uses session time, not the device's `receivedAt` (another clock, S11c review F1).
    @Test(arguments: [-100.0, 100.0])
    func strokeRateIgnoresTheDeviceClock(offset: Double) {
        var console = Console()
        var c = session()
        var first = console.reading()
        first.receivedAt = s(offset)
        c.feed(first, at: .zero)
        for t in 1...30 {
            var reading = t % 3 == 0 ? console.stroke() : console.reading()
            reading.receivedAt = s(Double(t) + offset)
            c.feed(reading, at: s(Double(t)))
        }
        let snap = c.snapshot(at: s(30.5))
        #expect(snap.strokeRate.map { (17...23).contains($0) } == true, "\(String(describing: snap.strokeRate))")
        #expect(snap.pace != nil)
    }

    /// The owner's rowing session of 2026-11-23 replayed as a cooldown (first reading is the
    /// baseline, 1 s ticks): stroke rate and pace are never `--` while strokes arrive and move calmly.
    @Test func captureAsCooldownIsContinuous() throws {
        let url = CaptureTests.dataDirectory.appendingPathComponent("Rower 2026-11-23 17-54.csv")
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        var counters = CounterAccumulator()
        counters.add(distanceMeters: 0, calories: 0, strokeCount: 0)
        var c = session()
        c.feed(RowerReading(totals: counters), at: .zero)
        var shown: [(t: Int, rate: Int?, pace: Duration?)] = []
        for line in lines.dropFirst() {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard let t = Int(cols[0]), let distance = Int(cols[1]), let strokes = Int(cols[2]),
                  let calories = Int(cols[3]) else { continue }
            counters.add(distanceMeters: distance, calories: calories, strokeCount: strokes)
            let at = Duration.seconds(t)
            let reading = RowerReading(strokeRate: Int(cols[4]), strokeCount: strokes, distanceMeters: distance,
                                       calories: calories, receivedAt: at, totals: counters, strokeRateAt: at)
            c.feed(reading, at: at)
            let snapshot = c.snapshot(at: at)
            shown.append((t, snapshot.strokeRate, snapshot.pace))
        }
        #expect(c.phase == .running)
        let rowing = shown.filter { (10...600).contains($0.t) }
        #expect(rowing.count > 500)
        #expect(rowing.allSatisfy { $0.rate != nil }, "\(rowing.filter { $0.rate == nil }.map(\.t))")
        let rates = rowing.compactMap(\.rate)
        #expect(zip(rates, rates.dropFirst()).allSatisfy { abs($0 - $1) <= 4 })
        // Pace needs a 5 s span of 10 m steps (as in the engine); after 20 s it is always shown.
        let paced = shown.filter { (20...600).contains($0.t) }
        #expect(paced.allSatisfy { $0.pace != nil }, "\(paced.filter { $0.pace == nil }.map(\.t))")
        let paces = paced.compactMap(\.pace).map { Double($0.components.seconds) }
        #expect(paces.allSatisfy { (60...400).contains($0) }, "\(paces.min() ?? 0)...\(paces.max() ?? 0)")
        // At ~5:00 /500 m a 30 s window holds only ~5 steps of 10 m: one step more or less moves
        // the pace by up to ~40 s (same StrokeRateEstimate as the engine), never a jump to --.
        let paceSteps = zip(paces, paces.dropFirst()).map { abs($0 - $1) }
        #expect(paceSteps.allSatisfy { $0 <= 40 }, "max step \(paceSteps.max() ?? 0)")
    }

    // MARK: Details, timeline

    @Test func detailsFromSamples() {
        let samples = [
            WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, hr: 150, level: 6),
            WorkoutSample(t: 2, distance: 10, strokes: 2, calories: 0, hr: nil, level: 5),
            WorkoutSample(t: 3, distance: 15, strokes: 3, calories: 0, hr: 120, level: 7),
        ]
        let details = CooldownDetails.make(samples: samples)
        #expect(details.levels == 5...7)
        #expect(details.hrStart == 150)
        #expect(details.hrEnd == 120)
        let none = CooldownDetails.make(samples: [WorkoutSample(t: 1, distance: 0, strokes: 0, calories: 0)])
        #expect(none.levels == nil && none.hrStart == nil && none.hrEnd == nil)
    }

    @Test func timelineContinuesWorkout() {
        let workout = [WorkoutSample(t: 1, distance: 10, strokes: 1, calories: 1),
                       WorkoutSample(t: 2, distance: 20, strokes: 2, calories: 3, phase: 0)]
        let cooldown = [WorkoutSample(t: 1, distance: 4, strokes: 1, calories: 0, hr: 100, level: 5),
                        WorkoutSample(t: 2, distance: 9, strokes: 2, calories: 1, hr: 99, level: 5)]
        let out = CooldownTimeline.continued(workout: workout, cooldown: cooldown)
        #expect(out.map(\.t) == [3, 4])
        #expect(out.map(\.distance) == [24, 29])
        #expect(out.map(\.strokes) == [3, 4])
        #expect(out.map(\.calories) == [3, 4])
        #expect(out.map(\.hr) == [100, 99])
        #expect(CooldownTimeline.continued(workout: [], cooldown: cooldown).map(\.t) == [1, 2])
    }

    // MARK: Summary, totals, goal

    @Test func summaryCodingKeepsOldEncodingsWithoutCooldown() throws {
        var summary = WorkoutSummary(
            id: UUID(), startDate: Date(timeIntervalSince1970: 0), target: nil, targetReached: true,
            elapsed: .seconds(60), distanceMeters: 200, strokes: 30, calories: 10, averagePace: nil,
            averageSPM: nil, maxSPM: nil, averageHR: nil, maxHR: nil)
        let old = try JSONEncoder().encode(summary)
        #expect(try JSONDecoder().decode(WorkoutSummary.self, from: old).cooldown == nil)
        summary.cooldown = CooldownSummary(elapsed: .seconds(90), distanceMeters: 100, strokes: 20, calories: 5)
        let data = try JSONEncoder().encode(summary)
        #expect(try JSONDecoder().decode(WorkoutSummary.self, from: data) == summary)
    }

    @Test func totalsAndGoalIncludeCooldown() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var summary = WorkoutSummary(
            id: UUID(), startDate: start, target: nil, targetReached: true,
            elapsed: .seconds(600), distanceMeters: 2000, strokes: 300, calories: 100, averagePace: nil,
            averageSPM: nil, maxSPM: nil, averageHR: nil, maxHR: nil)
        summary.cooldown = CooldownSummary(elapsed: .seconds(300), distanceMeters: 1000, strokes: 100, calories: 20)
        let interval = DateInterval(start: start.addingTimeInterval(-3600), duration: 7200)
        let total = PeriodTotals.total([summary], in: interval)
        #expect(total.distanceMeters == 3000)
        #expect(total.seconds == 900)
        #expect(total.calories == 120)
        #expect(total.workouts == 1)
        #expect(WeeklyProgress.of(.distance(km: 10), summaries: [summary], week: start, calendar: calendar).value == 3)
        #expect(WeeklyProgress.of(.time(minutes: 100), summaries: [summary], week: start, calendar: calendar).value == 15)
        #expect(WeeklyProgress.of(.workouts(5), summaries: [summary], week: start, calendar: calendar).value == 1)
    }
}
