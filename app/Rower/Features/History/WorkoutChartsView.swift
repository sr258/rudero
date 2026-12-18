import Charts
import RowerKit
import SwiftUI

/// What the charts' x axis shows (UC-18 AC1).
enum ChartAxis: String, CaseIterable {
    case time, distance
}

/// The charts of the detail; a chart is shown only if its series has data.
enum DetailChart: CaseIterable {
    case pace, strokeRate, heartRate, level

    func value(_ sample: WorkoutSample) -> Double? {
        switch self {
        case .pace: sample.pace
        case .strokeRate: sample.spm.map(Double.init)
        case .heartRate: sample.hr.map(Double.init)
        case .level: sample.level.map(Double.init)
        }
    }

    /// Charts with data for these samples (as the view draws them, after downsampling).
    static func visible(samples: [WorkoutSample]) -> [DetailChart] {
        let reduced = ChartSeries.downsample(samples)
        return allCases.filter { chart in !ChartSeries.runs(reduced, value: chart.value).isEmpty }
    }
}

/// Pace, stroke rate, heart rate and level over time or distance (UC-18 AC1). Charts without
/// data (no heart rate, manual rower) are left out.
struct WorkoutChartsView: View {
    let axis: ChartAxis
    /// Draws zone bands behind the heart rate line; `nil` = no bands.
    let zones: HeartRateZones?
    private let samples: [WorkoutSample]

    init(samples: [WorkoutSample], axis: ChartAxis, zones: HeartRateZones? = nil) {
        self.axis = axis
        self.zones = zones
        self.samples = ChartSeries.downsample(samples)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            chart("Pace", id: "pace", reversed: true, format: { LiveMetric.formatPace(.seconds($0)) }, value: DetailChart.pace.value)
            chart("Stroke rate", id: "spm", value: DetailChart.strokeRate.value)
            chart("Heart rate", id: "hr", zones: zones, value: DetailChart.heartRate.value)
            chart("Level", id: "level", stepped: true, value: DetailChart.level.value)
        }
        .accessibilityIdentifier("detail.charts")
    }

    @ViewBuilder
    private func chart(_ title: LocalizedStringKey, id: String, reversed: Bool = false, stepped: Bool = false, zones: HeartRateZones? = nil,
                       format: @escaping (Double) -> String = { LiveMetric.formatCount(Int($0.rounded())) },
                       value: @escaping (WorkoutSample) -> Double?) -> some View {
        let runs = ChartSeries.runs(samples, value: value)
        if !runs.isEmpty {
            // S06 C2 K9: clear space between the title and the chart.
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                let (yDomain, yTicks) = Self.yAxis(runs: runs, zones: zones)
                Chart {
                    if let zones { bands(zones, domain: yDomain) }
                    ForEach(Array(runs.enumerated()), id: \.offset) { index, run in
                        ForEach(Array(run.enumerated()), id: \.offset) { _, point in
                            mark(point, run: index, title: title, stepped: stepped)
                        }
                    }
                }
                .chartXScale(domain: xDomain)
                .yScale(explicit: yDomain, reversed: reversed)
                .chartXAxis {
                    AxisMarks(values: xTicks) { mark in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = mark.as(Double.self) { xLabel(v) }
                        }
                    }
                }
                .chartYAxis {
                    // Leading labels in a fixed-width frame: all plot areas start at the same x.
                    AxisMarks(position: .leading, values: yTicks) { mark in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = mark.as(Double.self) {
                                Text(verbatim: format(v)).monospacedDigit()
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                }
                .frame(height: 140)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("detail.chart.\(id)")
        }
    }

    /// The y domain and whole-number ticks of a chart (S06b: no repeated labels). The domain is the
    /// data range (zone range, flat range), widened to include the ticks.
    static func yAxis(runs: [[ChartSeries.Point]], zones: HeartRateZones?) -> (ClosedRange<Double>, [Double]) {
        let values = runs.flatMap { $0.map(\.value) }
        let base = zones.flatMap { hrDomain(runs: runs, zones: $0) } ?? flatDomain(runs: runs)
            ?? ((values.min() ?? 0)...(values.max() ?? 1))
        let ticks = AxisTicks.values(lower: base.lowerBound, upper: base.upperBound)
        return (min(base.lowerBound, ticks[0])...max(base.upperBound, ticks[ticks.count - 1]), ticks)
    }

    /// y domain with zones: from just below zone 1 (or the data) to just above HRmax (or the data).
    private static func hrDomain(runs: [[ChartSeries.Point]], zones: HeartRateZones) -> ClosedRange<Double>? {
        let values = runs.flatMap { $0.map(\.value) }
        guard let lo = values.min(), let hi = values.max() else { return nil }
        return (min(lo, Double(zones.lowerBounds[0])) - 5)...(max(hi, Double(zones.maxHR)) + 5)
    }

    /// A constant series (e.g. one level for the whole workout) gets no automatic y ticks, so
    /// its chart would have no label column and its plot would not line up with the others.
    private static func flatDomain(runs: [[ChartSeries.Point]]) -> ClosedRange<Double>? {
        let values = runs.flatMap { $0.map(\.value) }
        guard let lo = values.min(), let hi = values.max(), lo == hi else { return nil }
        return max(min(lo, 0), lo - 2)...(hi + 2)
    }

    @ChartContentBuilder
    private func bands(_ zones: HeartRateZones, domain: ClosedRange<Double>) -> some ChartContent {
        ForEach(1...5, id: \.self) { zone in
            RectangleMark(
                xStart: .value("From", xDomain.lowerBound), xEnd: .value("To", xDomain.upperBound),
                yStart: .value("Zone from", Double(zones.lowerBounds[zone - 1])),
                yEnd: .value("Zone to", zone == 5 ? domain.upperBound : Double(zones.lowerBounds[zone])))
                .foregroundStyle(HeartRateZoneStyle.color(zone).opacity(0.15))
        }
    }

    /// Time ticks at whole minutes (1, 2, 5, 10, 15, 30 or 60 min apart, at most about six);
    /// distance keeps the automatic ticks.
    private var xTicks: AxisMarkValues {
        guard axis == .time, let last = samples.last?.t, last >= 120 else { return .automatic }
        let minutes = [1, 2, 5, 10, 15, 30, 60]
        let step = 60 * (minutes.first { last / ($0 * 60) <= 5 } ?? 60)
        return .stride(by: Double(step))
    }

    @ChartContentBuilder
    private func mark(_ point: ChartSeries.Point, run: Int, title: LocalizedStringKey, stepped: Bool) -> some ChartContent {
        let line = LineMark(x: .value(xLabelKey, x(point)), y: .value(title, point.value),
                            series: .value(Text(verbatim: "run"), run))
        if stepped { line.interpolationMethod(.stepEnd) } else { line }
    }

    /// Ends exactly at the first and last sample; without it Charts rounds the domain up to a
    /// "nice" value and leaves empty space on the right.
    private var xDomain: ClosedRange<Double> {
        guard let first = samples.first, let last = samples.last else { return 0...1 }
        let lo = axis == .time ? Double(first.t) : Double(first.distance)
        let hi = axis == .time ? Double(last.t) : Double(last.distance)
        return lo...max(hi, lo + 1)
    }

    private var xLabelKey: LocalizedStringKey { axis == .time ? "Time" : "Distance" }

    private func x(_ point: ChartSeries.Point) -> Double {
        axis == .time ? Double(point.t) : Double(point.distance)
    }

    private func xLabel(_ value: Double) -> Text {
        switch axis {
        case .time:
            Text(verbatim: LiveMetric.formatTime(.seconds(value)))
        case .distance:
            Text("\((value / 1000).formatted(.number.precision(.fractionLength(0...1)))) km")
        }
    }
}

private extension View {
    @ViewBuilder func yScale(explicit: ClosedRange<Double>, reversed: Bool) -> some View {
        if reversed {
            chartYScale(domain: [explicit.upperBound, explicit.lowerBound])
        } else {
            chartYScale(domain: explicit)
        }
    }
}

#if DEBUG
#Preview("Time") { ScrollView { WorkoutChartsView(samples: Fixtures.detail().samples, axis: .time).padding() } }
#Preview("Flat pace") { ScrollView { WorkoutChartsView(samples: Fixtures.detail(flatPace: true).samples, axis: .time).padding() } }
#Preview("Distance") { ScrollView { WorkoutChartsView(samples: Fixtures.detail().samples, axis: .distance).padding() } }
#endif
