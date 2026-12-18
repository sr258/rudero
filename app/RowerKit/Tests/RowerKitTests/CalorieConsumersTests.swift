import Foundation
import Testing
@testable import RowerKit

struct CalorieConsumersTests {
    private func summary(calories: Int = 100, estimate: Int? = nil, cooldown: CooldownSummary? = nil,
                         target: SessionTarget? = nil, source: CalorieSource? = nil,
                         elapsed: Int = 600, start: TimeInterval = 1_795_361_400) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: Date(timeIntervalSince1970: start), target: target,
                       targetReached: target != nil, elapsed: .seconds(elapsed), distanceMeters: 1000, strokes: 0,
                       calories: calories, averagePace: nil, averageSPM: nil, maxSPM: nil, averageHR: nil,
                       maxHR: nil, cooldown: cooldown, estimatedCalories: estimate, calorieSource: source)
    }

    private func cooldown(console: Int, estimate: Int?) -> CooldownSummary {
        CooldownSummary(elapsed: .seconds(60), distanceMeters: 100, strokes: 0, calories: console,
                        estimatedCalories: estimate)
    }

    // MARK: CalorieDisplay

    @Test func displayValueFollowsSourceAndAvailability() {
        #expect(CalorieDisplay.value(console: 100, estimate: 80, source: .estimate) == (80, true))
        #expect(CalorieDisplay.value(console: 100, estimate: 80, source: .console) == (100, false))
        #expect(CalorieDisplay.value(console: 100, estimate: nil, source: .estimate) == (100, false))
    }

    @Test func wholeWorkoutAddsCooldownPartsWithFallback() {
        let s = summary(estimate: 80, cooldown: cooldown(console: 10, estimate: nil))
        #expect(CalorieDisplay.whole(s, source: .estimate) == (90, true))
        #expect(CalorieDisplay.whole(s, source: .console) == (110, false))
        let both = summary(estimate: 80, cooldown: cooldown(console: 10, estimate: 7))
        #expect(CalorieDisplay.whole(both, source: .estimate) == (87, true))
        let onlyCooldown = summary(cooldown: cooldown(console: 10, estimate: 7))
        #expect(CalorieDisplay.whole(onlyCooldown, source: .estimate) == (107, true))
    }

    // MARK: Bests

    @Test func caloriesBestsAreSplitBySourceConsoleFirst() {
        let target = SessionTarget.calories(300)
        let est = summary(target: target, source: .estimate, elapsed: 900)
        let old = summary(target: target, source: nil, elapsed: 1000, start: 1_795_000_000)
        let con = summary(target: target, source: .console, elapsed: 950, start: 1_795_100_000)
        let bests = PersonalBests.compute([est, old, con], levels: [:])
        #expect(bests.count == 2)
        #expect(bests[0].key.calorieSource == .console)
        #expect(bests[0].best.id == con.id)   // faster of the two console workouts
        #expect(bests[1].key.calorieSource == .estimate && bests[1].best.id == est.id)
    }

    @Test func otherTargetsIgnoreTheSource() {
        let target = SessionTarget.distance(meters: 2000)
        let a = summary(target: target, source: .estimate, elapsed: 500)
        let b = summary(target: target, source: .console, elapsed: 520, start: 1_795_000_000)
        let bests = PersonalBests.compute([a, b], levels: [:])
        #expect(bests.count == 1)
        #expect(bests[0].key.calorieSource == nil)
        #expect(bests[0].best.id == a.id)
    }

    @Test func isNewBestComparesWithinTheSameCalorieSource() {
        let target = SessionTarget.calories(300)
        let console = summary(target: target, source: .console, elapsed: 600, start: 1_795_000_000)
        let est = summary(target: target, source: .estimate, elapsed: 900)
        #expect(PersonalBests.isNewBest(est, level: nil, among: [console, est], levels: [:]))
        #expect(!PersonalBests.isNewBest(est, level: nil,
                                         among: [console, est, summary(target: target, source: .estimate, elapsed: 800, start: 1_795_000_001)],
                                         levels: [:]))
    }

    // MARK: Totals

    @Test func totalsMixSourcesAndMarkEstimates() {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_795_300_000), duration: 200_000)
        let withEstimate = summary(calories: 100, estimate: 80)
        let withoutEstimate = summary(calories: 50, estimate: nil, start: 1_795_361_500)
        let est = PeriodTotals.total([withEstimate, withoutEstimate], in: interval, source: .estimate)
        #expect(est.calories == 130 && est.hasEstimate)
        let con = PeriodTotals.total([withEstimate, withoutEstimate], in: interval, source: .console)
        #expect(con.calories == 150 && !con.hasEstimate)
        let none = PeriodTotals.total([withoutEstimate], in: interval, source: .estimate)
        #expect(none.calories == 50 && !none.hasEstimate)
    }

    // MARK: Health

    @Test func healthEnergyFollowsTheSourceIncludingCooldown() {
        let s = summary(calories: 100, estimate: 80, cooldown: cooldown(console: 10, estimate: 7))
        #expect(HealthWorkoutData.make(summary: s, samples: [], source: .estimate).energyKcal == 87)
        #expect(HealthWorkoutData.make(summary: s, samples: [], source: .console).energyKcal == 110)
        #expect(HealthWorkoutData.make(summary: s, samples: []).energyKcal == 110)
    }

    // MARK: Lap calories

    @Test func lapCaloriesUseTheChosenSeriesCarryingMissingValues() {
        var s = ExportFixture.summary
        s.estimatedCalories = 9
        // Fixture phases: 4 samples each; the estimate is 2 per second, missing at t = 4 and 9.
        let samples = ExportFixture.samples.map { sample -> WorkoutSample in
            var n = sample
            n.caloriesEstimate = (sample.t == 4 || sample.t == 9) ? nil : sample.t * 2
            return n
        }
        let est = ExportLaps.make(summary: s, samples: samples, source: .estimate)
        // t=4 carries 6, t=8 -> 16, t=12 -> 24.
        #expect(est.map(\.calories) == [6, 10, 8])
        let con = ExportLaps.make(summary: s, samples: samples, source: .console)
        #expect(con.map(\.calories) == [4, 4, 4])
        // Without a stored estimate the source has no effect.
        let plain = ExportLaps.make(summary: ExportFixture.summary, samples: samples, source: .estimate)
        #expect(plain.map(\.calories) == [4, 4, 4])
    }

    @Test func cooldownLapUsesItsOwnEstimateWithFallback() {
        var s = ExportFixture.summary
        s.estimatedCalories = 9
        s.cooldown = cooldown(console: 10, estimate: nil)
        #expect(ExportLaps.make(summary: s, samples: ExportFixture.samples, source: .estimate).last?.calories == 10)
        s.cooldown = cooldown(console: 10, estimate: 7)
        #expect(ExportLaps.make(summary: s, samples: ExportFixture.samples, source: .estimate).last?.calories == 7)
        #expect(ExportLaps.make(summary: s, samples: ExportFixture.samples, source: .console).last?.calories == 10)
    }

    @Test func tcxLapEnergyFollowsTheSource() {
        var s = ExportFixture.summary
        s.estimatedCalories = 9
        let samples = ExportFixture.samples.map { sample -> WorkoutSample in
            var n = sample
            n.caloriesEstimate = sample.t * 2
            return n
        }
        let est = String(decoding: TCXExport.data(summary: s, samples: samples, source: .estimate), as: UTF8.self)
        #expect(est.contains("<Calories>8</Calories>"))
        #expect(!est.contains("<Calories>4</Calories>"))
        let con = String(decoding: TCXExport.data(summary: s, samples: samples, source: .console), as: UTF8.self)
        #expect(con.contains("<Calories>4</Calories>"))
    }

    @Test func fitSessionEnergyFollowsTheSource() {
        var s = ExportFixture.summary
        s.estimatedCalories = 9
        #expect(FITExport.data(summary: s, samples: ExportFixture.samples, source: .estimate)
                != FITExport.data(summary: s, samples: ExportFixture.samples, source: .console))
        #expect(FITExport.data(summary: ExportFixture.summary, samples: ExportFixture.samples, source: .estimate)
                == FITExport.data(summary: ExportFixture.summary, samples: ExportFixture.samples, source: .console))
    }
}

struct SnapshotCalorieSourceTests {
    private func snapshot(estimate: Int?, source: CalorieSource) -> SessionSnapshot {
        SessionSnapshot(phase: .running, elapsed: .seconds(10), distanceMeters: 30, strokes: 5, calories: 7,
                        strokeRate: 24, heartRate: 140, pace: nil, level: 5, target: nil, targetProgress: nil,
                        targetRemaining: nil, estimatedCalories: estimate, calorieSource: source)
    }

    @Test func shownCaloriesFollowTheSessionSource() {
        #expect(snapshot(estimate: 9, source: .estimate).shownCalories == (9, true))
        #expect(snapshot(estimate: 9, source: .console).shownCalories == (7, false))
        #expect(snapshot(estimate: nil, source: .estimate).shownCalories == (7, false))
    }
}
