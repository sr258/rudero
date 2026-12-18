import RowerKit
import SwiftUI

/// 500 m splits (UC-18 AC2). A `Grid`, because `Table` collapses to one column on compact width.
struct SplitsTableView: View {
    let splits: [WorkoutSplit]

    var body: some View {
        if !splits.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Splits").font(.headline)
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text(verbatim: "#").gridColumnAlignment(.leading)
                        Text("Distance")
                        Text("Time")
                        Text("Pace")
                        Text("SPM")
                        Text("HR")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Divider()
                    ForEach(splits, id: \.index) { split in
                        GridRow {
                            Text(verbatim: "\(split.index)").gridColumnAlignment(.leading)
                            Text(verbatim: "\(LiveMetric.formatCount(split.distance)) m")
                            Text(verbatim: LiveMetric.formatTime(split.time))
                            Text(verbatim: LiveMetric.formatPace(split.pace))
                            Text(verbatim: split.averageSPM.map { LiveMetric.formatCount($0) } ?? "–")
                            Text(verbatim: split.averageHR.map { LiveMetric.formatCount($0) } ?? "–")
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .font(.subheadline.monospacedDigit())
            }
            .accessibilityIdentifier("detail.splits")
        }
    }
}

#if DEBUG
#Preview("Splits") {
    SplitsTableView(splits: WorkoutSplits.splits(samples: Fixtures.detail().samples)).padding()
}
#endif
