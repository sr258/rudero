import RowerKit
import SwiftUI

/// Results of the work phases of an interval workout (UC-10 AC5, UC-18 AC2). Same style as
/// `SplitsTableView`; shown instead of the 500 m splits.
struct IntervalResultsView: View {
    let results: [PhaseResult]

    var body: some View {
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Work intervals").font(.headline)
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text(verbatim: "#").gridColumnAlignment(.leading)
                        Text("Time")
                        Text("Distance")
                        Text("Pace")
                        Text("SPM")
                        Text("HR")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Divider()
                    ForEach(results, id: \.number) { r in
                        GridRow {
                            Text(verbatim: "\(r.number)").gridColumnAlignment(.leading)
                            Text(verbatim: LiveMetric.formatTime(.seconds(r.seconds)))
                            Text(verbatim: "\(LiveMetric.formatCount(r.meters)) m")
                            Text(verbatim: LiveMetric.formatPace(r.averagePace))
                            Text(verbatim: r.averageSPM.map { LiveMetric.formatCount($0) } ?? "–")
                            Text(verbatim: r.averageHR.map { LiveMetric.formatCount($0) } ?? "–")
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .font(.subheadline.monospacedDigit())
            }
            .accessibilityIdentifier("detail.intervalResults")
        }
    }
}

/// Splits for most workouts; the work-phase table for interval workouts that recorded phases.
struct WorkoutResultsTable: View {
    let target: SessionTarget?
    let samples: [WorkoutSample]

    /// Interval workouts with work phases show the phase table instead of the splits (UC-18 AC2).
    static func showsIntervalResults(target: SessionTarget?, samples: [WorkoutSample]) -> Bool {
        if case .intervals = target { return !IntervalResults.workPhases(samples: samples).isEmpty }
        return false
    }

    var body: some View {
        if Self.showsIntervalResults(target: target, samples: samples) {
            IntervalResultsView(results: IntervalResults.workPhases(samples: samples))
        } else {
            SplitsTableView(splits: WorkoutSplits.splits(samples: samples))
        }
    }
}

#if DEBUG
#Preview("Work intervals") {
    IntervalResultsView(results: IntervalResults.workPhases(samples: Fixtures.intervalDetail().samples)).padding()
}
#endif
