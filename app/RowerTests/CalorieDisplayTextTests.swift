import Foundation
import RowerKit
import Testing
@testable import Rower

/// S09b T5: the calorie display texts of every screen (Decisions 10-13).
@MainActor
struct CalorieDisplayTextTests {
    private let en = Locale(identifier: "en_US")

    private func summary(estimate: Int?, source: CalorieSource?, target: SessionTarget? = .calories(300),
                         cooldown: CooldownSummary? = nil) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(), startDate: Date(timeIntervalSince1970: 1_700_000_000), target: target, targetReached: true,
            elapsed: .seconds(1_200), distanceMeters: 4_000, strokes: 500, calories: 310,
            averagePace: .seconds(150), averageSPM: 24, maxSPM: 30, averageHR: 140, maxHR: 170,
            cooldown: cooldown, estimatedCalories: estimate, calorieSource: source)
    }

    @Test func unitPerSource() {
        #expect(CalorieText.unitKey(false) == "kcal")
        #expect(CalorieText.unitKey(true) == "kcal (est.)")
        #expect(CalorieText.amountText(1_234, isEstimate: true, locale: en) == "1,234 kcal (est.)")
        #expect(CalorieText.amountText(300, isEstimate: false, locale: en) == "300 kcal")
    }

    @Test func footnoteRule() {
        let withEstimate = summary(estimate: 342, source: .estimate)
        #expect(CalorieText.footnote(withEstimate, source: .estimate, locale: en)
            == "Calories estimated from your heart rate; the console counted 310 kcal.")
        #expect(CalorieText.footnote(withEstimate, source: .console, locale: en) == nil)
        let none = summary(estimate: nil, source: nil)
        #expect(CalorieText.footnote(none, source: .estimate, locale: en)
            == "No heart rate estimate for this workout; showing the console value.")
        #expect(CalorieText.footnote(none, source: .console, locale: en) == nil)
    }

    @Test func historyRowTargetLabel() {
        #expect(HistoryRowRules.calorieTargetText(summary(estimate: 342, source: .estimate), locale: en) == "300 kcal (est.)")
        #expect(HistoryRowRules.calorieTargetText(summary(estimate: nil, source: .console), locale: en) == "300 kcal")
        #expect(HistoryRowRules.calorieTargetText(summary(estimate: nil, source: nil), locale: en) == "300 kcal")
        #expect(HistoryRowRules.calorieTargetText(summary(estimate: 342, source: .estimate, target: .distance(meters: 2_000))) == nil)
    }

    @Test func statisticsLabelsAndTileUnit() {
        #expect(StatisticsRules.title(BestKey(target: .calories(300), level: 8, calorieSource: .estimate), locale: en)
            == "300 kcal (est.) · Level 8")
        #expect(StatisticsRules.title(BestKey(target: .calories(300), level: 8, calorieSource: .console), locale: en)
            == "300 kcal · Level 8")
        #expect(StatisticsRules.title(BestKey(target: .distance(meters: 2_000), level: 8), locale: en) == "2,000 m · Level 8")
        #expect(StatisticsRules.tileUnit(.calories, hasEstimate: true) == "kcal (est.)")
        #expect(StatisticsRules.tileUnit(.calories) == "kcal")
        #expect(StatisticsRules.tileUnit(.distance, hasEstimate: true) == "km")
    }

    @Test func pickerTileUnit() {
        #expect(TargetTile.parts(.calories(50), calorieSource: .estimate, locale: en).unit == "kcal (est.)")
        #expect(TargetTile.parts(.calories(50), locale: en).unit == "kcal")
        #expect(TargetTile.parts(.distance(meters: 500), calorieSource: .estimate, locale: en).unit == "m")
        #expect(TargetTile.text(.calories(50), calorieSource: .estimate, locale: en) == "50 kcal (est.)")
    }

    /// The line above Start follows the calorie tiles (review finding 3).
    @Test func pickerStartLineFollowsTheSource() {
        #expect(TargetPickerRules.summary(target: .calories(150), choice: nil, calorieSource: .estimate, locale: en)
            == "150 kcal (est.) · Solo")
        #expect(TargetPickerRules.summary(target: .calories(150), choice: nil, locale: en) == "150 kcal · Solo")
        #expect(TargetPickerRules.summary(target: .distance(meters: 2_000), choice: nil, calorieSource: .estimate,
                                          locale: en) == "2,000 m · Solo")
    }

    @Test func liveSnapshotShowsTheSessionSource() {
        var snapshot = SessionSnapshot(phase: .running, elapsed: .seconds(60), distanceMeters: 200, strokes: 30,
                                       calories: 10, strokeRate: 24, heartRate: 140, pace: .seconds(125), level: 8,
                                       target: .calories(300), targetProgress: 0.05, targetRemaining: 286,
                                       estimatedCalories: 14, calorieSource: .estimate)
        #expect(LiveMetric.calories.value(in: snapshot) == "14")
        #expect(LiveMetric.calories.unit(in: snapshot) == "kcal (est.)")
        #expect(TargetBars.doneText(snapshot) == "14 kcal (est.)")
        #expect(TargetBars.remainingValue(snapshot) == "286 kcal (est.)")
        snapshot.calorieSource = .console
        #expect(TargetBars.remainingValue(snapshot) == "286 kcal")
        #expect(LiveMetric.calories.value(in: snapshot) == "10")
        #expect(LiveMetric.calories.unit(in: snapshot) == "kcal")
        #expect(LiveMetric.distance.unit(in: snapshot) == "m")
    }
}
