import RowerKit
import SwiftUI

/// The values of one workout (UC-16 AC1): "–" for values the workout does not have.
/// Shared by the summary and, later, the workout detail.
struct WorkoutValuesGrid: View {
    let summary: WorkoutSummary
    /// Larger figures for wide screens (summary on iPad and Mac).
    var large = false
    @Environment(\.calorieSource) private var calorieSource

    /// Narrowest grid column; `SummaryLayout` derives its switch width from it.
    static func minimumColumnWidth(large: Bool) -> CGFloat { large ? 200 : 140 }
    /// Gap between the grid columns.
    static let columnSpacing: CGFloat = 8

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.minimumColumnWidth(large: large)),
                                     spacing: Self.columnSpacing, alignment: .topLeading)],
                  alignment: .leading, spacing: large ? 24 : 16) {
            cell("Time", LiveMetric.formatTime(summary.elapsed), id: "time")
            cell("Distance", LiveMetric.formatCount(summary.distanceMeters), unit: "m", id: "distance")
            cell("Average pace", summary.averagePace.map { LiveMetric.formatPace($0) }, unit: "/500 m", id: "pace")
            cell("Average stroke rate", summary.averageSPM.map { LiveMetric.formatCount($0) }, unit: "spm", id: "avgSPM")
            cell("Maximum stroke rate", summary.maxSPM.map { LiveMetric.formatCount($0) }, unit: "spm", id: "maxSPM")
            cell("Strokes", LiveMetric.formatCount(summary.strokes), id: "strokes")
            let calories = CalorieDisplay.workout(summary, source: calorieSource)
            cell("Calories", LiveMetric.formatCount(calories.kcal), unit: CalorieText.unitKey(calories.isEstimate),
                 id: "calories")
            cell("Average heart rate", summary.averageHR.map { LiveMetric.formatCount($0) }, unit: "bpm", id: "avgHR")
            cell("Maximum heart rate", summary.maxHR.map { LiveMetric.formatCount($0) }, unit: "bpm", id: "maxHR")
        }
    }

    private func cell(_ title: LocalizedStringKey, _ value: String?, unit: LocalizedStringKey? = nil,
                      id: String) -> some View {
        ValueCell(title: title, value: value, unit: unit, large: large, id: "summary.value.\(id)")
    }
}

/// One labelled value: "–" when the workout does not have it.
struct ValueCell: View {
    let title: LocalizedStringKey
    let value: String?
    var unit: LocalizedStringKey?
    var large = false
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(large ? .subheadline : .caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value ?? "–")
                    .font((large ? Font.largeTitle : .title2).monospacedDigit().bold())
                    .lineLimit(1).minimumScaleFactor(0.5)
                if value != nil, let unit {
                    Text(unit).font(large ? .subheadline : .caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
#Preview("Values") { WorkoutValuesGrid(summary: Fixtures.summary()).padding() }
#Preview("Large") { WorkoutValuesGrid(summary: Fixtures.summary(), large: true).padding() }
#Preview("No heart rate") { WorkoutValuesGrid(summary: Fixtures.summary(heartRate: false)).padding() }
#endif
