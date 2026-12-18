import RowerKit
import SwiftUI

/// Text and choice rules of the cooldown screens and the "Cooldown" section (UC-08 AC8, UC-16 AC1).
enum CooldownSectionRules {
    /// "5", or "5–7" when the level changed during the cooldown; `nil` without levels (manual rower).
    static func levelText(_ levels: ClosedRange<Int>?) -> String? {
        guard let levels else { return nil }
        return levels.lowerBound == levels.upperBound ? "\(levels.lowerBound)" : "\(levels.lowerBound)–\(levels.upperBound)"
    }

    /// "164 → 118" (first and last heart rate of the cooldown; the cell adds "bpm"), `nil` without
    /// a heart rate.
    static func heartRateText(start: Int?, end: Int?) -> String? {
        guard let start, let end else { return nil }
        return "\(start) → \(end)"
    }

    /// The hero of "Target reached": the distance for a time target, otherwise the time
    /// (distance, calorie and stroke targets, and the workout time of intervals and programs).
    static func hero(for target: SessionTarget?) -> LiveMetric {
        if case .time = target { return .distance }
        return .time
    }

    /// The hero value of the frozen result, formatted like the live screen.
    static func heroValue(_ metric: LiveMetric, result: WorkoutSummary) -> String {
        metric == .distance ? LiveMetric.formatCount(result.distanceMeters) : LiveMetric.formatTime(result.elapsed)
    }

    /// The one-row text of the compact layout, without its title: "7:52" or "1:23 · 240 m".
    static func compactText(hero: String, distance: Int?) -> String {
        guard let distance else { return " · \(hero)" }
        return " · \(hero) · \(LiveMetric.formatCount(distance)) m"
    }
}

/// Section "Cooldown" of the summary and the workout detail: shown only when the workout has a
/// cooldown. The values above it cover the workout up to "Target reached" (UC-16 AC1, UC-18 AC1).
struct CooldownSection: View {
    let cooldown: CooldownSummary
    /// Cooldown samples: the level range and the heart rate come from them.
    let samples: [WorkoutSample]
    var large = false
    @Environment(\.calorieSource) private var calorieSource

    var body: some View {
        let calories = CalorieDisplay.value(console: cooldown.calories, estimate: cooldown.estimatedCalories,
                                            source: calorieSource)
        let details = CooldownDetails.make(samples: samples)
        VStack(alignment: .leading, spacing: large ? 16 : 12) {
            Text("Cooldown").font(large ? .title2.bold() : .headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: WorkoutValuesGrid.minimumColumnWidth(large: large)),
                                         spacing: WorkoutValuesGrid.columnSpacing, alignment: .topLeading)],
                      alignment: .leading, spacing: large ? 24 : 16) {
                ValueCell(title: "Time", value: LiveMetric.formatTime(cooldown.elapsed), large: large,
                          id: "cooldown.time")
                ValueCell(title: "Distance", value: LiveMetric.formatCount(cooldown.distanceMeters), unit: "m",
                          large: large, id: "cooldown.distance")
                ValueCell(title: "Calories", value: LiveMetric.formatCount(calories.kcal),
                          unit: CalorieText.unitKey(calories.isEstimate),
                          large: large, id: "cooldown.calories")
                ValueCell(title: "Level", value: CooldownSectionRules.levelText(details.levels), large: large,
                          id: "cooldown.level")
                ValueCell(title: "Heart rate",
                          value: CooldownSectionRules.heartRateText(start: details.hrStart, end: details.hrEnd),
                          unit: "bpm", large: large, id: "cooldown.heartRate")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.cooldown")
    }
}

#if DEBUG
#Preview("Cooldown section") {
    CooldownSection(cooldown: Fixtures.cooldownSummary, samples: Fixtures.cooldownSamples()).padding()
}
#Preview("Cooldown section, no heart rate") {
    CooldownSection(cooldown: Fixtures.cooldownSummary, samples: Fixtures.cooldownSamples(heartRate: false)).padding()
}
#endif
