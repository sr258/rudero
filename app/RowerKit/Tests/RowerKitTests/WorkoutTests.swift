import Foundation
import Testing
@testable import RowerKit

private func snap(_ s: Double, d: Int = 0, spm: Int? = nil, hr: Int? = nil, pace: Duration? = nil,
                  level: Int = 8) -> SessionSnapshot {
    SessionSnapshot(phase: .running, elapsed: .seconds(s), distanceMeters: d, strokes: d / 10,
                    calories: d / 20, strokeRate: spm, heartRate: hr, pace: pace, level: level,
                    target: nil, targetProgress: nil, targetRemaining: nil)
}

private func sample(_ t: Int, _ d: Int, spm: Int? = nil, hr: Int? = nil) -> WorkoutSample {
    WorkoutSample(t: t, distance: d, strokes: 0, calories: 0, spm: spm, hr: hr)
}

struct WorkoutRecorderTests {
    @Test func recordsIntervalPhase() {
        var r = WorkoutRecorder()
        var s = snap(1)
        s.interval = IntervalStatus(phaseIndex: 3, isWork: false, repetition: 2, repetitions: 4,
                                    remainingSeconds: 30, remainingMeters: nil, progress: 0.5,
                                    next: nil, countdown: nil, strokeRate: nil)
        r.record(s, kind: .motorised)
        r.record(snap(2), kind: .motorised)
        #expect(r.samples.map(\.phase) == [3, nil])
    }

    @Test func oneSamplePerSecond() {
        var r = WorkoutRecorder()
        for i in 0...30 { r.record(snap(Double(i) / 10, d: i), kind: .motorised) }
        #expect(r.samples.map(\.t) == [1, 2, 3])
    }

    @Test func noSamplesWhilePaused() {
        var r = WorkoutRecorder()
        r.record(snap(1.2), kind: .motorised)
        for _ in 0..<50 { r.record(snap(1.9), kind: .motorised) }   // paused: elapsed frozen
        r.record(snap(2.1), kind: .motorised)
        #expect(r.samples.map(\.t) == [1, 2])
    }

    @Test func finishAppendsOnlyWhenNeeded() {
        var r = WorkoutRecorder()
        r.record(snap(3.0), kind: .motorised)
        r.finish(snap(3.4), kind: .motorised)
        #expect(r.samples.map(\.t) == [1, 2, 3])
        r.finish(snap(5.2, d: 40), kind: .motorised)
        #expect(r.samples.map(\.t) == [1, 2, 3, 4, 5])
    }

    @Test func skippedSecondIsFilledWithCurrentValues() {
        var r = WorkoutRecorder()
        r.record(snap(72.2, d: 100, spm: 20), kind: .motorised)
        r.record(snap(72.9, d: 100, spm: 20), kind: .motorised)
        #expect(r.samples.count == 72)
        r.record(snap(74.0, d: 120, spm: 22), kind: .motorised)
        #expect(r.samples.suffix(3).map(\.t) == [72, 73, 74])
        #expect(r.samples.suffix(2).allSatisfy { $0.distance == 120 && $0.spm == 22 })
    }

    @Test func irregularUpdatesWithPausesGiveContiguousUniqueSeconds() {
        var r = WorkoutRecorder()
        // Irregular update times, a frozen clock (pause) and jumps of up to 3 s.
        let elapsed = [0.3, 1.1, 1.1, 3.7, 3.9, 3.9, 3.9, 3.9, 4.2, 7.05, 7.5, 8.0, 8.0, 11.9]
        for e in elapsed { r.record(snap(e), kind: .motorised) }
        r.finish(snap(11.9), kind: .motorised)
        r.finish(snap(13.2), kind: .motorised)
        #expect(r.samples.map(\.t) == Array(1...13))
    }

    @Test func firstSampleAtTwoAlsoRecordsOne() {
        var r = WorkoutRecorder()
        r.record(snap(2.0, d: 10), kind: .motorised)
        #expect(r.samples.map(\.t) == [1, 2])
    }

    @Test func finishFillsGap() {
        var r = WorkoutRecorder()
        r.finish(snap(3.5, d: 10), kind: .motorised)
        #expect(r.samples.map(\.t) == [1, 2, 3])
    }

    @Test func recorderStoresBothRates() {
        var r = WorkoutRecorder()
        var s = snap(1, spm: 24)
        s.consoleStrokeRate = 31
        s.countStrokeRate = 23
        r.record(s, kind: .motorised)
        #expect(r.samples[0].spm == 24 && r.samples[0].spmConsole == 31 && r.samples[0].spmCount == 23)
    }

    @Test func manualRowerHasNoLevel() throws {
        var r = WorkoutRecorder()
        r.record(snap(1, level: 8), kind: .manual)
        r.record(snap(2, level: 8), kind: .motorised)
        #expect(r.samples[0].level == nil)
        #expect(r.samples[1].level == 8)
    }

    @Test func paceConverted() throws {
        var r = WorkoutRecorder()
        r.record(snap(1, pace: .seconds(125)), kind: .motorised)
        r.record(snap(2), kind: .motorised)
        #expect(r.samples[0].pace == 125)
        #expect(r.samples[1].pace == nil)
    }
}

struct WorkoutSummaryTests {
    private let id = UUID()
    private let date = Date(timeIntervalSince1970: 1_000_000)

    @Test func averagesAndMax() throws {
        let samples = [sample(1, 10, spm: 20, hr: 100), sample(2, 20, spm: 25, hr: nil), sample(3, 30, spm: nil, hr: 120)]
        let result = SessionResult(elapsed: .seconds(300), distanceMeters: 1000, strokes: 90, calories: 50,
                                   averagePace: .seconds(150), target: .distance(meters: 1000), targetReached: true)
        let s = WorkoutSummary.make(id: id, startDate: date, result: result, samples: samples)
        #expect(s.averageSPM == 23)   // 22.5 rounds to 23
        #expect(s.maxSPM == 25)
        #expect(s.averageHR == 110)
        #expect(s.maxHR == 120)
        #expect(s.averagePace == .seconds(150))
        #expect(s.targetReached)
    }

    @Test func nilWithoutValuesAndZeroMeters() {
        let result = SessionResult(elapsed: .seconds(20), distanceMeters: 0, strokes: 0, calories: 0,
                                   averagePace: nil, target: nil, targetReached: false)
        let s = WorkoutSummary.make(id: id, startDate: date, result: result, samples: [sample(1, 0)])
        #expect(s.averagePace == nil)
        #expect(s.averageSPM == nil && s.maxSPM == nil && s.averageHR == nil && s.maxHR == nil)
    }

    @Test func fromSnapshot() throws {
        let s = WorkoutSummary.make(id: id, startDate: date, snapshot: snap(250, d: 1000, spm: 24),
                                    target: .time(seconds: 600), samples: [sample(1, 10, spm: 24)])
        #expect(!s.targetReached)
        #expect(s.target == .time(seconds: 600))
        #expect(s.elapsed == .seconds(250))
        #expect(s.distanceMeters == 1000)
        #expect(s.averagePace == .seconds(125))
        #expect(s.averageSPM == 24)
    }

    /// A checkpoint keeps the session's calorie source (recovery) and stores the estimate only when
    /// a second used the formula (review S09b finding 2).
    @Test func fromSnapshotKeepsCalorieSourceAndEstimateRule() {
        var snapshot = snap(120, d: 400)
        snapshot.estimatedCalories = 9
        snapshot.calorieSource = .estimate
        let withHR = WorkoutSummary.make(id: id, startDate: date, snapshot: snapshot, target: .calories(50),
                                         samples: [sample(1, 5, hr: 85), sample(2, 10, hr: 120)])
        #expect(withHR.calorieSource == .estimate)
        #expect(withHR.estimatedCalories == 9)
        let lowHR = WorkoutSummary.make(id: id, startDate: date, snapshot: snapshot, target: .calories(50),
                                        samples: [sample(1, 5, hr: 89), sample(2, 10)])
        #expect(lowHR.estimatedCalories == nil)
        #expect(lowHR.calorieSource == .estimate)
        let console = WorkoutSummary.make(id: id, startDate: date, snapshot: snap(10), target: nil, samples: [])
        #expect(console.calorieSource == .console)
        #expect(console.estimatedCalories == nil)
    }

    @Test func zeroSPMIgnored() {
        let samples = [sample(1, 0, spm: 0), sample(2, 5, spm: 20), sample(3, 10, spm: 24), sample(4, 10, spm: 0)]
        let result = SessionResult(elapsed: .seconds(4), distanceMeters: 10, strokes: 2, calories: 0,
                                   averagePace: nil, target: nil, targetReached: false)
        let s = WorkoutSummary.make(id: id, startDate: date, result: result, samples: samples)
        #expect(s.averageSPM == 22)
        #expect(s.maxSPM == 24)
        let zeroOnly = WorkoutSummary.make(id: id, startDate: date, result: result, samples: [sample(1, 0, spm: 0)])
        #expect(zeroOnly.averageSPM == nil && zeroOnly.maxSPM == nil)
        #expect(WorkoutSplits.splits(samples: samples)[0].averageSPM == 22)
    }
}

struct WorkoutSplitsTests {
    @Test func emptyIsEmpty() { #expect(WorkoutSplits.splits(samples: []).isEmpty) }

    @Test func exactCrossingAndRemainder() throws {
        // 5 m per second: 500 m at t = 100, 1000 m at t = 200, final 50 m at t = 210.
        let samples = (1...210).map { sample($0, $0 * 5, spm: 20, hr: 130) }
        let splits = WorkoutSplits.splits(samples: samples)
        #expect(splits.count == 3)
        #expect(splits[0].time == .seconds(100))
        #expect(splits[0].pace == .seconds(100))
        #expect(splits[1].time == .seconds(100))
        #expect(splits[2].distance == 50)
        #expect(splits[2].time == .seconds(10))
        #expect(splits[0].averageSPM == 20 && splits[0].averageHR == 130)
        #expect(splits.map(\.index) == [1, 2, 3])
    }

    @Test func interpolatesBetweenSamples() throws {
        let samples = [sample(1, 0), sample(11, 1000)]   // 100 m/s after t = 1
        let splits = WorkoutSplits.splits(samples: samples)
        #expect(splits.count == 2)
        // Between (1 s, 0 m) and (11 s, 1000 m): 500 m at 6 s, 1000 m at 11 s.
        #expect(splits[0].time == .seconds(6))
        #expect(splits[1].time == .seconds(5))
    }

    @Test func noRemainderWhenExact() {
        let samples = (1...100).map { sample($0, $0 * 5) }
        #expect(WorkoutSplits.splits(samples: samples).count == 1)
    }

    @Test func shortWorkoutSingleSplit() throws {
        let splits = WorkoutSplits.splits(samples: [sample(1, 3), sample(2, 7)])
        #expect(splits.count == 1)
        #expect(splits[0].distance == 7)
    }
}

struct ChartSeriesTests {
    @Test func smallUnchanged() {
        let s = (1...600).map { sample($0, $0) }
        #expect(ChartSeries.downsample(s) == s)
    }

    @Test func largeReducesTo600() {
        let s = (1...7200).map { sample($0, $0, spm: 20) }
        let d = ChartSeries.downsample(s)
        #expect(d.count == 600)
        #expect(d.last?.t == 7200)
        #expect(d.last?.distance == 7200)
        #expect(d[0].spm == 20)
    }

    @Test func nilsIgnored() throws {
        var s = (1...1200).map { sample($0, $0) }
        s[0].hr = 100
        s[1].hr = 120
        s[0].pace = 100
        let d = ChartSeries.downsample(s, maxPoints: 600)
        #expect(d[0].hr == 110)
        #expect(d[0].pace == 100)
        #expect(d[1].hr == nil)
        #expect(d[1].pace == nil)
    }
}

struct ChartRunsTests {
    @Test func gapsSplitRuns() {
        var s = (1...10).map { sample($0, $0 * 10) }
        for i in 0..<10 { s[i].pace = 120 }
        s[0].pace = nil
        s[1].pace = nil
        s[5].pace = nil
        let runs = ChartSeries.runs(s, value: { $0.pace })
        #expect(runs.count == 2)
        #expect(runs[0].map(\.t) == [3, 4, 5])
        #expect(runs[1].map(\.t) == [7, 8, 9, 10])
    }

    @Test func allNilGivesNoRuns() {
        let s = (1...5).map { sample($0, $0) }
        #expect(ChartSeries.runs(s, value: { $0.hr.map(Double.init) }).isEmpty)
    }
}

struct WorkoutCodecTests {
    @Test func phaseRoundTripAndOldBlob() throws {
        let s = [WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, phase: 2),
                 WorkoutSample(t: 2, distance: 10, strokes: 1, calories: 0)]
        let data = try WorkoutSampleCodec.encode(s)
        #expect(try WorkoutSampleCodec.decode(data) == s)
        #expect(String(decoding: data, as: UTF8.self).components(separatedBy: "\"i\"").count == 2)
        let old = Data(#"[{"t":1,"d":5,"s":1,"c":0}]"#.utf8)
        #expect(try WorkoutSampleCodec.decode(old).first?.phase == nil)
    }

    @Test func roundTrip() throws {
        let s = [WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, spm: 22, hr: nil, level: 9, pace: 130.5),
                 WorkoutSample(t: 2, distance: 10, strokes: 1, calories: 0)]
        let data = try WorkoutSampleCodec.encode(s)
        #expect(try WorkoutSampleCodec.decode(data) == s)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("\"h\""))
    }

    @Test func timing7200() throws {
        let s = (1...7200).map { WorkoutSample(t: $0, distance: $0, strokes: $0 / 3, calories: $0 / 6,
                                               spm: 22, hr: 140, level: 9, pace: 130.25) }
        let clock = ContinuousClock()
        var data = Data()
        let elapsed = try clock.measure { data = try WorkoutSampleCodec.encode(s) }
        print("Encoding 7200 samples: \(elapsed), \(data.count) bytes")
        #expect(try WorkoutSampleCodec.decode(data).count == 7200)
    }
}

struct WorkoutTypeTests {
    @Test func mapping() {
        #expect(WorkoutType.of(nil) == .justRow)
        #expect(WorkoutType.of(.distance(meters: 1)) == .distance)
        #expect(WorkoutType.of(.time(seconds: 1)) == .time)
        #expect(WorkoutType.of(.calories(1)) == .calories)
        #expect(WorkoutType.of(.strokes(1)) == .strokes)
        #expect(WorkoutType.of(.intervals(IntervalWorkout.presets[0])) == .intervals)
        #expect(WorkoutType.allCases == [.all, .justRow, .distance, .time, .calories, .strokes,
                                         .intervals, .program])
    }
}

struct DemoWorkoutGeneratorTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    @Test func examplesDeterministicAndCovering() {
        let all = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        let b = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        #expect(all.map(\.summary) == b.map(\.summary))
        #expect(all.map(\.samples) == b.map(\.samples))
        // The first ten are the recent examples, one of every workout type.
        let a = Array(all.prefix(10))
        let types = Set(a.map { WorkoutType.of($0.summary.target) })
        #expect(types == Set(WorkoutType.allCases).subtracting([.all]))
        for w in a {
            #expect(w.summary.startDate < now)
            #expect(w.summary.startDate > now.addingTimeInterval(-22 * 86400))
            #expect(!w.samples.isEmpty)
            #expect(w.summary.elapsed >= .seconds(300) && w.summary.elapsed <= .seconds(1800 + 60))
            let last = w.samples.last!
            #expect(last.t == Int(w.summary.elapsed.components.seconds) && last.distance == w.summary.distanceMeters)
            switch w.summary.target {
            case .distance(let m): #expect(w.summary.distanceMeters >= m)
            case .time(let sec): #expect(w.summary.elapsed == .seconds(sec))
            case .calories(let c): #expect(w.summary.calories >= c)
            case .strokes(let n): #expect(w.summary.strokes >= n)
            case .intervals, .program: #expect(w.summary.targetReached)
            case nil: #expect(!w.summary.targetReached)
            }
            let pace = w.summary.averagePace!
            #expect(pace > .seconds(110) && pace < .seconds(170))
        }
    }

    @Test func historySpansTwoYearsWithProgressions() {
        let all = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        let summaries = all.map(\.summary)
        let oldest = summaries.map(\.startDate).min()!
        #expect(now.timeIntervalSince(oldest) > 700 * 86_400)
        #expect(Set(summaries.map(\.id)).count == summaries.count)
        // Mostly 2-4 workouts per week, some empty weeks.
        var perWeek: [Int: Int] = [:]
        for s in summaries { perWeek[Int(now.timeIntervalSince(s.startDate) / (7 * 86_400)), default: 0] += 1 }
        let weeks = 0..<104
        #expect(weeks.filter { perWeek[$0] == nil }.count >= 8)
        #expect(weeks.filter { (perWeek[$0] ?? 0) >= 2 }.count >= 70)
        // Every target type is present, 1 min and 2,000 m progress, some targets are not reached.
        let levels = Dictionary(uniqueKeysWithValues: all.compactMap { w in
            WorkoutLevel.dominant(w.samples).map { (w.summary.id, $0) } })
        let bests = PersonalBests.compute(summaries, levels: levels)
        func longest(_ target: SessionTarget) -> Int {
            bests.filter { $0.key.target == target }.map(\.progression.count).max() ?? 0
        }
        for target in [SessionTarget.distance(meters: 2000), .time(seconds: 60)] { #expect(longest(target) >= 3) }
        for target in [SessionTarget.distance(meters: 500), .distance(meters: 1000), .distance(meters: 5000),
                       .time(seconds: 240), .time(seconds: 1800)] {
            #expect(longest(target) >= 2)
        }
        // Two levels per target (8 and 12).
        for target in [SessionTarget.distance(meters: 2000), .distance(meters: 500), .time(seconds: 240)] {
            #expect(Set(bests.filter { $0.key.target == target }.compactMap(\.key.level)) == [8, 12])
        }
        #expect(summaries.contains { $0.target == .distance(meters: 100) && $0.targetReached })
        #expect(summaries.contains { $0.target != nil && !$0.targetReached })
        // Samples: the newest ~20 and every ghost reference, nothing more.
        let references = Set(GhostReferences.candidates(summaries).map(\.id))
        for w in all where references.contains(w.summary.id) { #expect(!w.samples.isEmpty) }
        let withSamples = all.filter { !$0.samples.isEmpty }.count
        #expect(withSamples >= 20 && withSamples <= references.count + 25)
        #expect(Set(WorkoutType.allCases).subtracting([.all]) == Set(summaries.map { WorkoutType.of($0.target) }))
    }

    @Test func someReachedWorkoutsHaveACooldown() throws {
        let all = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        let withCooldown = all.filter { $0.summary.cooldown != nil }
        #expect(withCooldown.count > 5)
        #expect(withCooldown.count < all.filter { $0.summary.targetReached && !$0.samples.isEmpty }.count)
        for w in withCooldown {
            let summary = w.summary
            #expect(summary.targetReached && !w.samples.isEmpty)
            let cooldown = try #require(summary.cooldown)
            let last = try #require(w.cooldownSamples.last)
            #expect((180...360).contains(last.t) && cooldown.elapsed == .seconds(last.t))
            #expect(cooldown.distanceMeters == last.distance && cooldown.strokes == last.strokes
                    && cooldown.calories == last.calories)
            #expect(w.cooldownSamples.map(\.t) == Array(1...last.t))
            let workoutLevel = try #require(w.samples.compactMap(\.level).min())
            #expect(w.cooldownSamples.allSatisfy { ($0.level ?? 99) < workoutLevel || $0.level == 1 })
            #expect(w.cooldownSamples.contains { $0.hr != nil })
        }
        // The others have neither summary nor samples.
        #expect(all.filter { $0.summary.cooldown == nil }.allSatisfy { $0.cooldownSamples.isEmpty })
    }

    @Test func cooldownDoesNotChangeTheBests() {
        let all = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        var stripped = all.map(\.summary)
        for i in stripped.indices { stripped[i].cooldown = nil }
        let levels = Dictionary(uniqueKeysWithValues: all.map { ($0.summary.id, $0.samples.last?.level ?? 8) })
        let with = GhostReferences.bests(in: all.map(\.summary), levels: levels)
        let without = GhostReferences.bests(in: stripped, levels: levels)
        #expect(with.map(\.best.id) == without.map(\.best.id))
        #expect(with.map(\.best.elapsed) == without.map(\.best.elapsed))
        #expect(with.map(\.best.distanceMeters) == without.map(\.best.distanceMeters))
    }

    @Test func intervalExampleCarriesPhases() {
        let a = DemoWorkoutGenerator.examples(now: now, calendar: calendar)
        let w = a.first { WorkoutType.of($0.summary.target) == .intervals }!
        #expect(w.samples.allSatisfy { $0.phase != nil })
        #expect(w.samples.last!.phase == 14)
        let results = IntervalResults.workPhases(samples: w.samples)
        #expect(results.count == 8)
        #expect(results.allSatisfy { $0.seconds == 60 && $0.meters > 0 })
        // Program example has no phases.
        let p = a.first { WorkoutType.of($0.summary.target) == .program }!
        #expect(p.samples.allSatisfy { $0.phase == nil })
        // ... and follows the Rising tide profile (15 min, peak 12: 45 s segments).
        let profile = ResistanceProgram.classic[0].levels(peak: 12, range: 1...24)
        #expect(p.samples.first { $0.t == 44 }?.level == profile[0])
        #expect(p.samples.first { $0.t == 450 }?.level == profile[10])
        #expect(p.samples.last?.level == profile[19])
    }

    @Test func bulkSizes() {
        let w = DemoWorkoutGenerator.bulk(count: 1000, now: now, calendar: calendar)
        #expect(w.count == 1000)
        #expect(w.filter { !$0.samples.isEmpty }.count == 20)
        #expect(w.contains { $0.samples.count == 7200 })
        #expect(Set(w.map(\.summary.id)).count == 1000)
        #expect(w[999].samples.isEmpty && w[999].summary.distanceMeters > 0)
        #expect(w[0].summary.startDate > w[999].summary.startDate)
    }
}

struct WorkoutSampleCodingTests {
    private func decode(_ json: String) throws -> WorkoutSample {
        try JSONDecoder().decode(WorkoutSample.self, from: Data(json.utf8))
    }

    @Test func oldJSONWithoutSourceDecodes() throws {
        let s = try decode(#"{"t":1,"d":2,"s":3,"c":4,"h":120}"#)
        #expect(s.hr == 120)
        #expect(s.hrSource == nil)
    }

    @Test func roundTripBothSources() throws {
        for source in [HeartRateSource.strap, .rower] {
            let s = WorkoutSample(t: 1, distance: 2, strokes: 3, calories: 4, hr: 100, hrSource: source)
            let back = try JSONDecoder().decode(WorkoutSample.self, from: JSONEncoder().encode(s))
            #expect(back == s)
        }
        let json = String(decoding: try JSONEncoder().encode(
            WorkoutSample(t: 1, distance: 2, strokes: 3, calories: 4, hr: 100, hrSource: .strap)), as: UTF8.self)
        #expect(json.contains(#""hs":"s""#))
        let none = String(decoding: try JSONEncoder().encode(
            WorkoutSample(t: 1, distance: 2, strokes: 3, calories: 4)), as: UTF8.self)
        #expect(!none.contains("hs"))
    }

    @Test func ratesRoundTripAndOldJSONDecodes() throws {
        let s = WorkoutSample(t: 1, distance: 2, strokes: 3, calories: 4, spmConsole: 30, spmCount: 22)
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(WorkoutSample.self, from: data) == s)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains(#""sc":30"#) && json.contains(#""sn":22"#))
        let none = String(decoding: try JSONEncoder().encode(
            WorkoutSample(t: 1, distance: 2, strokes: 3, calories: 4)), as: UTF8.self)
        #expect(!none.contains("sc") && !none.contains("sn"))
        let old = try decode(#"{"t":1,"d":2,"s":3,"c":4}"#)
        #expect(old.spmConsole == nil && old.spmCount == nil)
        let unknown = try decode(#"{"t":1,"d":2,"s":3,"c":4,"sc":5,"zz":1}"#)
        #expect(unknown.spmConsole == 5)
    }

    @Test func unknownSourceDecodesAsNil() throws {
        #expect(try decode(#"{"t":1,"d":2,"s":3,"c":4,"hs":"x"}"#).hrSource == nil)
        #expect(try decode(#"{"t":1,"d":2,"s":3,"c":4,"hs":7}"#).hrSource == nil)
    }

    @Test func recorderCopiesSourceOnlyWithHR() {
        var r = WorkoutRecorder()
        var withHR = snap(1, hr: 130)
        withHR.heartRateSource = .strap
        var noHR = snap(2)
        noHR.heartRateSource = .rower
        r.record(withHR, kind: .motorised)
        r.record(noHR, kind: .motorised)
        #expect(r.samples.map(\.hrSource) == [.strap, nil])
    }

    @Test func demoSamplesWithHRHaveRowerSource() {
        let samples = DemoWorkoutGenerator.examples(now: Date(timeIntervalSince1970: 1_800_000_000))
            .flatMap(\.samples)
        #expect(!samples.isEmpty)
        #expect(samples.filter { $0.hr != nil }.allSatisfy { $0.hrSource == .rower })
    }
}
