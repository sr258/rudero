import RowerKit
import SwiftUI

extension WorkoutType {
    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .justRow: "Just row"
        case .distance: "Distance"
        case .time: "Time"
        case .calories: "Calories"
        case .strokes: "Strokes"
        case .intervals: "Intervals"
        case .program: "Program"
        }
    }
}

enum HistoryRowRules {
    /// "300 kcal" of a calorie target workout, "300 kcal (est.)" when it was rowed on the estimate
    /// (S09b Decision 12); `nil` for other workouts.
    static func calorieTargetText(_ summary: WorkoutSummary, locale: Locale = .current) -> String? {
        guard case .calories(let kcal) = summary.target else { return nil }
        return CalorieText.amountText(kcal, isEstimate: summary.calorieSource == .estimate, locale: locale)
    }
}

/// One workout in the History list: date, type, time, distance, average pace (UC-17 AC1).
struct HistoryRow: View {
    let summary: WorkoutSummary
    var isDemo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(summary.startDate, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                    .font(.headline)
                Spacer(minLength: 0)
                IntervalFormat.typeLabel(summary.target).foregroundStyle(.secondary).lineLimit(1)
                if isDemo {
                    Text("Demo")
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(.tint.opacity(0.2), in: Capsule())
                }
            }
            // Wraps below 400 pt (UC-26 style): three values side by side, else stacked.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { values }
                VStack(alignment: .leading, spacing: 2) { values }
            }
            .font(.subheadline.monospacedDigit())
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.row")
    }

    @ViewBuilder private var values: some View {
        Text(verbatim: LiveMetric.formatTime(summary.elapsed))
        if let target = HistoryRowRules.calorieTargetText(summary) { Text(verbatim: target) }
        Text("\(LiveMetric.formatCount(summary.distanceMeters)) m")
        if let pace = summary.averagePace {
            Text("\(LiveMetric.formatPace(pace)) /500 m")
        } else {
            Text(verbatim: "–")
        }
    }
}

#if DEBUG
#Preview("Row") { HistoryRow(summary: Fixtures.summary()).padding() }
#Preview("Demo, compact") { HistoryRow(summary: Fixtures.summary(), isDemo: true).frame(width: 320).padding() }
#endif
