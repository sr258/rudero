import Foundation
import Testing
@testable import RowerKit

private let male = CalorieProfile(weightKg: 80, age: 45, sex: .male)
private let female = CalorieProfile(weightKg: 65, age: 45, sex: .female)

struct CalorieFormulaTests {
    @Test func maleFormulaMatchesHandComputedValue() {
        // (-55.0969 + 0.6309*140 + 0.1988*80 + 0.2017*45) / 4.184 - 80/60
        let value = CalorieEstimate.activeKcalPerMinute(heartRate: 140, profile: male)
        #expect(abs(value - 12.5789) < 0.001)
    }

    @Test func femaleFormulaMatchesHandComputedValue() {
        // (-20.4022 + 0.4472*140 - 0.1263*65 + 0.074*45) / 4.184 - 65/60
        let value = CalorieEstimate.activeKcalPerMinute(heartRate: 140, profile: female)
        #expect(abs(value - 7.8378) < 0.001)
    }

    @Test func restingShareIsSubtractedAndClampedAtZero() {
        let low = CalorieProfile(weightKg: 250, age: 10, sex: .female)
        #expect(CalorieEstimate.activeKcalPerMinute(heartRate: 90, profile: low) == 0)
    }

    @Test func thresholdIs90() {
        var below = CalorieEstimator(profile: male)
        below.addSecond(heartRate: 89, consoleIncrease: 1)
        #expect(below.usedFormula == false)
        #expect(below.kcal == 1)
        var at = CalorieEstimator(profile: male)
        at.addSecond(heartRate: 90, consoleIncrease: 1)
        #expect(at.usedFormula)
    }

    @Test func secondWithoutHeartRateUsesConsoleIncrease() {
        var e = CalorieEstimator(profile: male)
        e.addSecond(heartRate: nil, consoleIncrease: 2)
        e.addSecond(heartRate: nil, consoleIncrease: 0)
        #expect(e.kcal == 2)
        #expect(e.usedFormula == false)
    }

    @Test func kcalIsFlooredOfTheFractionalSum() {
        var e = CalorieEstimator(profile: male)
        for _ in 0..<5 { e.addSecond(heartRate: 140, consoleIncrease: 0) }  // 5 × 0.2096 = 1.048
        #expect(e.kcal == 1)
        for _ in 0..<5 { e.addSecond(heartRate: 140, consoleIncrease: 0) }  // 2.096
        #expect(e.kcal == 2)
    }

    @Test func missingFieldsAndCalorieProfile() {
        #expect(Profile().missingCalorieFields() == [.birthYear, .weight, .sex])
        #expect(Profile(birthYear: 1980, weightKg: 80).missingCalorieFields() == [.sex])
        #expect(Profile(birthYear: 1980, weightKg: 80).calorieProfile(in: 2026) == nil)
        let complete = Profile(birthYear: 1981, weightKg: 80, sex: .male)
        #expect(complete.missingCalorieFields().isEmpty)
        #expect(complete.calorieProfile(in: 2026) == CalorieProfile(weightKg: 80, age: 45, sex: .male))
    }

    @Test func effectiveSource() {
        let complete = Profile(birthYear: 1981, weightKg: 80, sex: .female)
        let incomplete = Profile(birthYear: 1981, weightKg: 80)
        #expect(CalorieSource.effective(preferred: .estimate, profile: complete, year: 2026) == .estimate)
        #expect(CalorieSource.effective(preferred: .console, profile: complete, year: 2026) == .console)
        #expect(CalorieSource.effective(preferred: .estimate, profile: incomplete, year: 2026) == .console)
    }

    /// The gate replay (plan): `Fixtures/captures/Rower 2026-11-23 17-54.csv`, male 80 kg 45 y, sums to 302.98 kcal (gate table: 303, rounded), shown floored: 302.
    @Test func replayOfExportGives302Floored() throws {
        let url = CaptureTests.dataDirectory.appendingPathComponent("Rower 2026-11-23 17-54.csv")
        let text = try String(contentsOf: url, encoding: .utf8)
        var estimator = CalorieEstimator(profile: male)
        var previous = 0
        for line in text.split(whereSeparator: \.isNewline).dropFirst() {
            let c = line.split(separator: ",", omittingEmptySubsequences: false)
            let calories = Int(Double(c[3]) ?? 0)
            estimator.addSecond(heartRate: Int(c[5]), consoleIncrease: calories - previous)
            previous = calories
        }
        #expect(estimator.kcal == 302)
    }
}

// MARK: - Engine and cooldown

private struct Console {
    var counters = CounterAccumulator()
    var distance = 0
    var calories = 0
    var strokes = 0

    mutating func reading() -> RowerReading {
        counters.add(distanceMeters: distance, calories: calories, strokeCount: strokes)
        return RowerReading(strokeRate: 24, strokeCount: strokes, distanceMeters: distance,
                            calories: calories, totals: counters)
    }

    /// One stroke: +10 m, +1 kcal.
    mutating func stroke() -> RowerReading {
        strokes += 1
        distance += 10
        calories += 1
        return reading()
    }
}

private func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

private func engine(_ console: inout Console, target: SessionTarget? = nil, profile: CalorieProfile? = male,
                    source: CalorieSource = .estimate) -> SessionEngine {
    SessionEngine(target: target, level: 9, levelRange: 1...24, kind: .motorised, autoPause: false,
                  reading: console.reading(), at: .zero, calorieProfile: profile, calorieSource: source)
}

extension SessionEngine {
    fileprivate mutating func feed(_ reading: RowerReading?, hr: Int? = 140, at: Duration) {
        update(reading: reading, connected: true, levelRange: levelRange, kind: kind,
               strapHeartRate: hr, at: at)
    }
}

struct CalorieEngineTests {
    @Test func snapshotIsNilWithoutProfile() {
        var console = Console()
        var e = engine(&console, profile: nil)
        for t in 1...5 { e.feed(console.stroke(), at: s(Double(t))) }
        #expect(e.snapshot(at: s(5)).estimatedCalories == nil)
        #expect(e.snapshot(at: s(5)).calories == 5)
        #expect(e.end(at: s(12))?.estimatedCalories == nil)
    }

    @Test func estimateAdvancesPerWorkoutSecond() {
        var console = Console()
        var e = engine(&console)
        e.feed(console.stroke(), at: s(1))  // starts running at 1 s
        for t in 2...11 { e.feed(console.stroke(), at: s(Double(t))) }
        // 10 running seconds at 140 bpm: 10 × 12.5789 / 60 = 2.096
        #expect(e.snapshot(at: s(11)).estimatedCalories == 2)
        #expect(e.snapshot(at: s(11)).calories == 11)
        let result = e.end(at: s(11))
        #expect(result?.estimatedCalories == 2)
        #expect(result?.calorieSource == .estimate)
    }

    @Test func pauseAddsNothingAndDroppedIncreaseDoesNotCount() {
        var console = Console()
        var e = engine(&console)
        for t in 1...3 { e.feed(console.stroke(), at: s(Double(t))) }
        e.pause(at: s(3))
        let before = e.snapshot(at: s(3)).estimatedCalories
        // Long pause; the console keeps counting calories (connection-paused-like drop after grace).
        e.feed(console.reading(), at: s(60))
        #expect(e.snapshot(at: s(60)).estimatedCalories == before)
        // Fallback seconds (no HR) after resuming count only the shown increase.
        e.resume(at: s(60))
        console.calories += 7
        e.feed(console.reading(), hr: nil, at: s(62))
        // seconds 3 -> 5 crossed: 0 on the first, the console increase (≤ 7, shown) on the last.
        let after = e.snapshot(at: s(62)).estimatedCalories ?? 0
        #expect(after >= (before ?? 0))
        #expect(after <= (before ?? 0) + 7)
    }

    @Test func droppedPauseIncreaseIsNotInTheEstimate() {
        var console = Console()
        var e = engine(&console)
        for t in 1...3 { e.feed(console.stroke(), at: s(Double(t))) }  // running from 1 s
        e.pause(at: s(3))  // 2 formula seconds at 140 bpm: 0.42 kcal; console shows 3
        console.calories += 10  // counted after the grace, without a stroke: dropped
        e.feed(console.reading(), at: s(60))
        e.resume(at: s(60))
        console.calories += 2
        e.feed(console.reading(), hr: nil, at: s(62))  // 2 fallback seconds, shown increase 2
        #expect(e.snapshot(at: s(62)).calories == 5)
        #expect(e.snapshot(at: s(62)).estimatedCalories == 2)  // 0.42 + 2, not + 12
    }

    /// The export replayed through the engine as console readings with the strap heart rate:
    /// the live estimate is never nil, never falls and grows at a plausible rate.
    @Test func replayOfExportThroughEngine() throws {
        let url = CaptureTests.dataDirectory.appendingPathComponent("Rower 2026-11-23 17-54.csv")
        let text = try String(contentsOf: url, encoding: .utf8)
        var console = Console()
        var e = engine(&console)
        var previous = 0
        var seconds = 0
        for line in text.split(whereSeparator: \.isNewline).dropFirst() {
            let c = line.split(separator: ",", omittingEmptySubsequences: false)
            guard let t = Int(c[0]) else { continue }
            console.distance = Int(c[1]) ?? console.distance
            console.strokes = Int(c[2]) ?? console.strokes
            console.calories = Int(Double(c[3]) ?? 0)
            e.feed(console.reading(), hr: Int(c[5]), at: s(Double(t)))
            guard e.phase == .running else { continue }
            seconds += 1
            let estimate = try #require(e.snapshot(at: s(Double(t))).estimatedCalories)
            #expect(estimate >= previous)
            #expect(estimate - previous <= 2)
            previous = estimate
        }
        #expect(seconds > 1400)
        // Estimator replay over the rows: 302.98 kcal. The engine also counts the 7 seconds the
        // export skips (late updates, I-05) and starts at the first stroke: 304.
        #expect((300...306).contains(previous))
    }

    @Test func multipleSecondsInOneUpdateUseCurrentHeartRate() {
        var console = Console()
        var e = engine(&console)
        e.feed(console.stroke(), at: s(1))
        e.feed(console.stroke(), hr: 140, at: s(61))  // 60 s in one update
        let est = e.snapshot(at: s(61)).estimatedCalories ?? 0
        #expect(est == 12)  // 60 × 12.5789 / 60 = 12.58
    }

    @Test func consoleIncreaseGoesToLastCrossedSecondOnFallback() {
        var console = Console()
        var e = engine(&console)
        e.feed(console.stroke(), hr: nil, at: s(1))
        console.calories += 5
        e.feed(console.reading(), hr: nil, at: s(4))  // crosses 3 s with 6 kcal on the console
        #expect(e.snapshot(at: s(4)).estimatedCalories == 6)
    }

    @Test func calorieTargetUsesEstimateOrConsole() {
        var console = Console()
        var viaEstimate = engine(&console, target: .calories(2))
        var console2 = Console()
        var viaConsole = engine(&console2, target: .calories(2), source: .console)
        viaEstimate.feed(console.stroke(), at: s(1))
        viaConsole.feed(console2.stroke(), at: s(1))
        for t in 2...3 {
            viaEstimate.feed(console.stroke(), at: s(Double(t)))
            viaConsole.feed(console2.stroke(), at: s(Double(t)))
        }
        // Console reaches 2 kcal at the second stroke; the estimate (0.21 kcal/s) is far behind.
        #expect(viaConsole.phase == .ended(.targetReached))
        #expect(viaEstimate.phase == .running)
        #expect(viaEstimate.snapshot(at: s(3)).targetRemaining == 2)
        for t in 4...15 { viaEstimate.feed(console.stroke(), at: s(Double(t))) }
        #expect(viaEstimate.phase == .ended(.targetReached))
        #expect(viaEstimate.result?.estimatedCalories == 2)
    }

    @Test func consoleSourceStillComputesEstimate() {
        var console = Console()
        var e = engine(&console, source: .console)
        e.feed(console.stroke(), at: s(1))
        for t in 2...11 { e.feed(console.stroke(), at: s(Double(t))) }
        #expect(e.snapshot(at: s(11)).estimatedCalories == 2)
        #expect(e.end(at: s(11))?.calorieSource == .console)
    }

    @Test func resultHasNoEstimateWithoutFormulaSeconds() {
        var console = Console()
        var e = engine(&console)
        for t in 1...12 { e.feed(console.stroke(), hr: 80, at: s(Double(t))) }
        let result = e.end(at: s(12))
        #expect(result?.estimatedCalories == nil)
        #expect(e.snapshot(at: s(12)).estimatedCalories == e.snapshot(at: s(12)).calories)  // console fallback
    }

    @Test func cooldownEstimate() {
        var console = Console()
        var c = CooldownSession(level: 3, range: 1...5, kind: .motorised, at: .zero,
                                calorieProfile: male, calorieSource: .estimate)
        c.update(reading: console.reading(), connected: true, kind: .motorised, strapHeartRate: 120, at: s(0))
        for t in 1...10 {
            c.update(reading: console.stroke(), connected: true, kind: .motorised, strapHeartRate: 120, at: s(Double(t)))
        }
        // 9 running seconds at 120 bpm: (-55.0969+75.708+15.904+9.0765)/4.184 - 1.3333 = 9.8 → 9 × 9.8/60
        let expected = CalorieEstimate.activeKcalPerMinute(heartRate: 120, profile: male) * 9 / 60
        #expect(c.snapshot(at: s(10)).estimatedCalories == Int(expected))
        c.finish(at: s(10))
        let summary = c.summary(at: s(10))
        #expect(summary?.estimatedCalories == Int(expected))
        #expect(c.snapshot(at: s(99)).estimatedCalories == Int(expected))
    }

    @Test func cooldownWithoutProfileHasNoEstimate() {
        var console = Console()
        var c = CooldownSession(level: 3, range: 1...5, kind: .motorised, at: .zero)
        c.update(reading: console.reading(), connected: true, kind: .motorised, at: s(0))
        c.update(reading: console.stroke(), connected: true, kind: .motorised, at: s(1))
        c.update(reading: console.stroke(), connected: true, kind: .motorised, at: s(5))
        c.finish(at: s(5))
        #expect(c.summary(at: s(5))?.estimatedCalories == nil)
        #expect(c.snapshot(at: s(5)).estimatedCalories == nil)
    }
}

struct CalorieSampleTests {
    @Test func recorderWritesEstimate() {
        var recorder = WorkoutRecorder()
        let snapshot = SessionSnapshot(
            phase: .running, elapsed: .seconds(2), distanceMeters: 20, strokes: 2, calories: 1,
            strokeRate: nil, heartRate: 140, pace: nil, level: 5, target: nil, targetProgress: nil,
            targetRemaining: nil, estimatedCalories: 3)
        recorder.record(snapshot, kind: .motorised)
        #expect(recorder.samples.map(\.caloriesEstimate) == [3, 3])
    }

    @Test func codecRoundTripWithAndWithoutEstimate() throws {
        let with = WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, caloriesEstimate: 4)
        let without = WorkoutSample(t: 2, distance: 5, strokes: 1, calories: 0)
        let data = try WorkoutSampleCodec.encode([with, without])
        #expect(try WorkoutSampleCodec.decode(data) == [with, without])
        let json = String(decoding: try JSONEncoder().encode(with), as: UTF8.self)
        #expect(json.contains("\"ce\":4"))
        #expect(!String(decoding: try JSONEncoder().encode(without), as: UTF8.self).contains("\"ce\""))
    }

    @Test func oldJSONDecodesWithNilEstimate() throws {
        let old = #"{"t":1,"d":5,"s":1,"c":0}"#
        let sample = try JSONDecoder().decode(WorkoutSample.self, from: Data(old.utf8))
        #expect(sample.caloriesEstimate == nil)
    }

    @Test func summaryCarriesEstimateAndSource() {
        let result = SessionResult(elapsed: .seconds(60), distanceMeters: 100, strokes: 10, calories: 5,
                                   averagePace: nil, target: nil, targetReached: false,
                                   estimatedCalories: 14, calorieSource: .estimate)
        let summary = WorkoutSummary.make(id: UUID(), startDate: Date(), result: result, samples: [])
        #expect(summary.estimatedCalories == 14)
        #expect(summary.calorieSource == .estimate)
        let old = try? JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(
            WorkoutSummary(id: UUID(), startDate: Date(), target: nil, targetReached: false, elapsed: .seconds(1),
                           distanceMeters: 1, strokes: 1, calories: 1, averagePace: nil, averageSPM: nil,
                           maxSPM: nil, averageHR: nil, maxHR: nil)))
        #expect(old?.estimatedCalories == nil)
    }
}
