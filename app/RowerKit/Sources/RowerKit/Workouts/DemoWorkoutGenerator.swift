import Foundation

/// Deterministic example workouts for demo mode, previews and performance seeding (UC-17 AC5, NFR-04).
/// No `Date()` inside: `now` and `calendar` are injected.
public enum DemoWorkoutGenerator {
    public struct Workout: Sendable {
        public var summary: WorkoutSummary
        public var samples: [WorkoutSample]
        /// Samples of `summary.cooldown` (t = 1, 2, ... cooldown seconds); empty without a cooldown.
        public var cooldownSamples: [WorkoutSample]

        public init(summary: WorkoutSummary, samples: [WorkoutSample], cooldownSamples: [WorkoutSample] = []) {
            self.summary = summary
            self.samples = samples
            self.cooldownSamples = cooldownSamples
        }
    }

    /// About two years of workouts (UC-17 AC5): the first 10 cover Just row and every workout type
    /// over the last 21 days (8 x 1:00 / 1:00 intervals and the 15 min Rising tide program are the
    /// last two of them), followed by `history`. The newest ~20 and every ghost reference carry samples.
    public static func examples(now: Date, calendar: Calendar = .current) -> [Workout] {
        var rng = SplitMix64(seed: 42)
        let targets: [SessionTarget?] = [
            nil, .distance(meters: 2000), .time(seconds: 20 * 60), .calories(150),
            .strokes(500), .distance(meters: 5000), nil, .time(seconds: 10 * 60),
            .intervals(IntervalWorkout.presets[0]), .program(ProgramRun(programID: 0, minutes: 15, peakLevel: 12)),
        ]
        let days = [1, 3, 5, 8, 11, 14, 17, 20, 6, 12]
        let recent = zip(targets, days).enumerated().map { i, pair in
            var level = 6 + (i * 3) % 9
            if Self.hasTimeOrDistance(pair.0) { level = Self.alternatingLevel(i) }
            return workout(index: i, target: pair.0, daysAgo: pair.1, level: level, now: now,
                           calendar: calendar, withSamples: true, rng: &rng)
        }
        return recent + history(firstIndex: recent.count, now: now, calendar: calendar)
    }

    /// Workouts with a time or distance target row on two levels, 8 and 12, alternating, so the demo
    /// shows several levels per target (UC-19 AC2).
    private static func alternatingLevel(_ index: Int) -> Int { index % 2 == 0 ? 8 : 12 }

    private static func hasTimeOrDistance(_ target: SessionTarget?) -> Bool {
        switch target {
        case .time, .distance: true
        default: false
        }
    }

    /// Standard targets (with a progression of 3-6 entries each, some not reached) and filler
    /// workouts, older than the first 10 examples. Two consecutive weeks of every nine stay empty.
    private static func history(firstIndex: Int, now: Date, calendar: Calendar) -> [Workout] {
        var rng = SplitMix64(seed: 1234)
        var index = firstIndex
        var result: [Workout] = []

        // (target, entries, pace of the oldest entry per 500 m)
        let standard: [(SessionTarget, Int, Double)] = [
            (.distance(meters: 100), 4, 130), (.distance(meters: 500), 4, 118),
            (.distance(meters: 1000), 5, 124), (.distance(meters: 2000), 6, 132),
            (.distance(meters: 5000), 4, 140), (.time(seconds: 60), 5, 114),
            (.time(seconds: 240), 4, 124), (.time(seconds: 30 * 60), 3, 142),
        ]
        for (k, entry) in standard.enumerated() {
            let (target, n, oldestPace) = entry
            for j in 0..<n {
                let age = n - 1 - j                       // 0 = newest
                let daysAgo = 25 + age * (670 / n) + (k * 5 + j * 3) % 11
                let step = k == 0 ? 14.0 : 6.0                  // seconds per 500 m gained per entry
                let pace = oldestPace - Double(n - 1 - age) * step + Double(rng.next() % 3) - 1
                let cut: Double = (j == 1 && k % 2 == 0 && n >= 4) ? 0.9 : 1
                result.append(workout(index: index, target: target, daysAgo: daysAgo, level: Self.alternatingLevel(j),
                                      now: now, calendar: calendar, withSamples: true, rng: &rng,
                                      basePace: pace, cut: cut))
                index += 1
            }
        }

        let fillerTargets: [SessionTarget?] = [
            nil, .calories(150), .strokes(500), nil, .intervals(IntervalWorkout.presets[0]),
            .program(ProgramRun(programID: 0, minutes: 15, peakLevel: 12)), .calories(200),
        ]
        var fillerCount = 0
        for week in 3...104 where week % 9 != 4 && week % 9 != 5 {
            let perWeek = 2 + (week * 7) % 3
            for d in 0..<perWeek {
                let daysAgo = week * 7 + [0, 2, 4, 5][d]
                let target = fillerTargets[(week + d) % fillerTargets.count]
                result.append(workout(index: index, target: target, daysAgo: daysAgo, level: 6 + (week + d) % 9,
                                      now: now, calendar: calendar, withSamples: fillerCount < 10, rng: &rng))
                index += 1
                fillerCount += 1
            }
        }
        return result
    }

    /// `count` workouts, one per ~day backwards; the newest 20 have samples, one of them 2 hours
    /// long (7,200 samples); the others carry summary values only.
    public static func bulk(count: Int, now: Date, calendar: Calendar = .current) -> [Workout] {
        var rng = SplitMix64(seed: 7)
        return (0..<max(count, 0)).map { i in
            let withSamples = i < 20
            let target: SessionTarget? = i == 3 ? .time(seconds: 7200) : [nil, .distance(meters: 3000),
                .time(seconds: 900 + (i % 5) * 300), .calories(120), .strokes(400)][i % 5]
            return workout(index: i, target: target, daysAgo: i + 1, level: 6 + i % 9, now: now,
                           calendar: calendar, withSamples: withSamples, rng: &rng)
        }
    }

    private static func workout(index: Int, target: SessionTarget?, daysAgo: Int, level: Int, now: Date,
                                calendar: Calendar, withSamples: Bool,
                                rng: inout SplitMix64, basePace paceOverride: Double? = nil,
                                cut: Double = 1) -> Workout {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        let start = calendar.date(bySettingHour: 6 + index % 14, minute: (index * 7) % 60, second: 0, of: day) ?? day
        let drawnPace = 120.0 + Double(rng.next() % 41)      // 2:00 ... 2:40 per 500 m
        let basePace = paceOverride ?? drawnPace
        let baseSPM = 20 + Int(rng.next() % 9)               // 20 ... 28
        let baseHR = 110 + Int(rng.next() % 41)              // 110 ... 160
        let id = UUID(uuid: (UInt8(truncatingIfNeeded: index), UInt8(truncatingIfNeeded: index >> 8), 0, 0,
                             0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))

        // Duration in seconds: from the target, or 5 ... 30 min.
        let duration: Int
        var phaseEnds: [Int] = []   // cumulative end second of every interval phase
        switch target {
        case .time(let s): duration = s
        case .distance(let m): duration = Int(Double(m) / 500 * basePace)
        case .calories(let c): duration = c * 6
        case .strokes(let n): duration = n * 60 / baseSPM
        case .intervals(let w):
            var total = 0
            for p in w.phases {
                switch p.phase.length {
                case .time(let s): total += s
                case .distance(let m): total += Int(Double(m) / 500 * basePace)
                }
                phaseEnds.append(total)
            }
            duration = total
        case .program(let run): duration = run.totalSeconds
        case nil: duration = 300 + Int(rng.next() % 1501)
        }
        let kcalPerSecond = 0.17

        if !withSamples {
            var distance = Int(Double(duration) / basePace * 500) / 10 * 10
            if case .distance(let m) = target { distance = max(distance, m) }
            let strokes = duration * baseSPM / 60
            let summary = WorkoutSummary(
                id: id, startDate: start, target: target, targetReached: target != nil,
                elapsed: .seconds(duration), distanceMeters: distance, strokes: strokes,
                calories: Int(Double(duration) * kcalPerSecond),
                averagePace: distance > 0 ? .seconds(Double(duration) * 500 / Double(distance)) : nil,
                averageSPM: baseSPM, maxSPM: baseSPM + 4, averageHR: baseHR, maxHR: baseHR + 15)
            return Workout(summary: summary, samples: [])
        }

        var samples: [WorkoutSample] = []
        samples.reserveCapacity(duration)
        var distance = 0.0, strokes = 0.0
        // Row for `duration` seconds, and for count targets on until the target is reached, so that
        // `targetReached` matches the values.
        func reached(_ s: WorkoutSample) -> Bool {
            switch target {
            case .distance(let m): s.distance >= Int(Double(m) * cut)
            case .calories(let c): s.calories >= c
            case .strokes(let n): s.strokes >= n
            case .time: s.t >= Int(Double(duration) * cut)
            case .intervals, .program, nil: s.t >= duration
            }
        }
        // A program example rows its profile, so its level chart shows the steps (S06 C2 K9).
        var programLevels: (run: ProgramRun, levels: [Int])?
        if case .program(let run) = target, let program = ResistanceProgram.classic.first(where: { $0.id == run.programID }) {
            programLevels = (run, program.levels(peak: run.peakLevel, range: 1...24))
        }
        for t in 1...(2 * max(duration, 1)) {
            let level = programLevels.map { $0.levels[$0.run.segment(atSeconds: t)] } ?? level
            let wave = sin(Double(t) / 60)
            // Like the recorder: the sample at a boundary second already carries the next phase.
            let phase = phaseEnds.isEmpty ? nil : phaseEnds.firstIndex { t < $0 } ?? phaseEnds.count - 1
            // Intervals: faster work phases, easier rest phases.
            let phaseShift = phase.map { $0 % 2 == 0 ? -8.0 : 25.0 } ?? 0
            let pace = basePace + phaseShift + 6 * wave + Double(rng.next() % 3)
            let spm = baseSPM + Int((2 * wave).rounded()) + (phase.map { $0 % 2 == 0 ? 3 : -4 } ?? 0)
            distance += 500 / pace
            strokes += Double(spm) / 60
            let hr = baseHR + Int(10 * Double(t) / Double(max(duration, 1))) + Int(rng.next() % 3)
            samples.append(WorkoutSample(
                t: t, distance: Int(distance) / 10 * 10, strokes: Int(strokes),
                calories: Int(Double(t) * kcalPerSecond), spm: spm, hr: hr, level: level,
                pace: t < 8 ? nil : pace, phase: phase, hrSource: .rower,
                spmConsole: spm, spmCount: spm))
            if reached(samples[samples.count - 1]) { break }
        }
        let end = samples.last!
        let result = SessionResult(
            elapsed: .seconds(end.t), distanceMeters: end.distance, strokes: end.strokes,
            calories: end.calories,
            averagePace: end.distance > 0 ? .seconds(Double(end.t) * 500 / Double(end.distance)) : nil,
            target: target, targetReached: target != nil && cut == 1)
        var summary = WorkoutSummary.make(id: id, startDate: start, result: result, samples: samples)
        // About every third reached-target workout (UC-17 AC5) gets a cooldown. It draws nothing from
        // `rng`, so every other value of the demo history stays as it was.
        guard summary.targetReached, index % 3 == 1 else { return Workout(summary: summary, samples: samples) }
        let cooldown = cooldownSamples(index: index, after: end, level: level, baseSPM: baseSPM, basePace: basePace)
        if let last = cooldown.last {
            summary.cooldown = CooldownSummary(elapsed: .seconds(last.t), distanceMeters: last.distance,
                                               strokes: last.strokes, calories: last.calories)
        }
        return Workout(summary: summary, samples: samples, cooldownSamples: cooldown)
    }

    /// 3 to 6 minutes at a lower level, slower and easier, with the heart rate falling; counters start
    /// at 0 like a recorded cooldown (UC-08 AC8).
    private static func cooldownSamples(index: Int, after end: WorkoutSample, level: Int, baseSPM: Int,
                                        basePace: Double) -> [WorkoutSample] {
        let seconds = 180 + (index * 37) % 181
        let cooldownLevel = max(1, min(level - 1, level / 2))
        let pace = basePace + 35
        let spm = max(14, baseSPM - 7)
        let startHR = end.hr ?? 130
        var distance = 0.0, strokes = 0.0
        return (1...seconds).map { t in
            distance += 500 / pace
            strokes += Double(spm) / 60
            let hr = max(80, startHR - (startHR - 95) * t / seconds)
            return WorkoutSample(
                t: t, distance: Int(distance) / 10 * 10, strokes: Int(strokes),
                calories: Int(Double(t) * 0.1), spm: spm, hr: hr, level: cooldownLevel,
                pace: t < 8 ? nil : pace, hrSource: .rower, spmConsole: spm, spmCount: spm)
        }
    }
}

struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
