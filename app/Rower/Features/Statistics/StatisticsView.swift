import Charts
import RowerKit
import SwiftUI

extension StatsPeriod {
    var title: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

extension StatsMetric {
    var title: LocalizedStringKey {
        switch self {
        case .distance: "Distance"
        case .time: "Time"
        case .workouts: "Workouts"
        case .calories: "Calories"
        }
    }
}

/// Period totals and personal bests (UC-19 AC1, AC2, AC5). Plain values, so previews and the
/// gallery need no store; rows push values that `StatisticsScreen` resolves.
struct StatisticsView: View {
    var page: PeriodPage?
    var bests: [PersonalBest]
    var hasWorkouts: Bool
    @Binding var period: StatsPeriod
    @Binding var metric: StatsMetric
    var onShow: (Date) -> Void = { _ in }
    /// The saved workouts are still being fetched off the main actor (NFR-24).
    var isLoading = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("statistics.loading")
            } else if hasWorkouts {
                list
            } else {
                ContentUnavailableView("No workouts yet", systemImage: "chart.bar")
                    .accessibilityIdentifier("statistics.empty")
            }
        }
        .navigationTitle("Statistics")
    }

    private var list: some View {
        List {
            Section {
                VStack(spacing: 20) {
                    #if os(iOS)
                    periodPicker
                    #endif
                    if let page {
                        navigation(page)
                        tiles(page.total)
                        chart(page)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Section {
                Text("Personal bests")
                    .font(.headline)
                    .listRowSeparator(.hidden)
                if bests.isEmpty {
                    Text("Reach a target to set a personal best.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("statistics.noBests")
                }
                // Type headers as rows, not plain-list section headers: those add a large gap below
                // "Personal bests" and stick to the top while scrolling.
                ForEach(StatisticsRules.groups(bests), id: \.group) { entry in
                    Text(entry.group.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                        .listRowSeparator(.hidden)
                        // Close to its rows, apart from the group above.
                        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 0, trailing: 16))
                    ForEach(entry.bests, id: \.key) { best in
                        NavigationLink(value: best.key) {
                            LabeledContent {
                                Text(verbatim: StatisticsRules.resultText(best.best, key: best.key))
                                    .monospacedDigit()
                            } label: {
                                Text(verbatim: StatisticsRules.title(best.key))
                            }
                            // 36 + 2 × 8 insets: the 52 pt rows of before the header rows (NFR-22).
                            .frame(minHeight: 36)
                        }
                        .accessibilityIdentifier("statistics.best")
                    }
                }
                if !bests.isEmpty {
                    Text("Only workouts with exactly this target and level count.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }
        // Plain style: no grouped-list gap between the title and the period control.
        .listStyle(.plain)
        // Header rows take their text height, not the 44 pt default; best rows keep their own minimum.
        .environment(\.defaultMinListRowHeight, 0)
        #if os(macOS)
        // On macOS a segmented control inside a List row (an NSTableView cell) loops the view graph
        // through accessibility on every update: 100 % CPU, frozen window (I-09). It sits above the list.
        .safeAreaInset(edge: .top, spacing: 0) {
            periodPicker
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
        }
        #endif
    }

    private var periodPicker: some View {
        Picker("Period", selection: $period) {
            ForEach(StatsPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 360)
        .accessibilityIdentifier("statistics.period")
    }

    /// Previous / next around the period title; disabled at the bounds.
    private func navigation(_ page: PeriodPage) -> some View {
        HStack(spacing: 8) {
            arrow("chevron.left", label: "Previous period", id: "statistics.previous", to: page.previous)
            // One line where it fits; the week across the year end may take two at 320 pt.
            ViewThatFits(in: .horizontal) {
                periodTitle(StatisticsRules.periodTitle(page.interval, period: page.period)).lineLimit(1)
                // Two lines broken at the dash, never inside a date.
                periodTitle(StatisticsRules.periodTitleLines(page.interval, period: page.period)
                    .joined(separator: "\n"))
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            arrow("chevron.right", label: "Next period", id: "statistics.next", to: page.next)
        }
    }

    private func periodTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.headline)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("statistics.periodTitle")
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, id: String, to date: Date?) -> some View {
        Button {
            if let date { onShow(date) }
        } label: {
            Image(systemName: symbol)
                .font(.title2.bold())
                // The bordered circle adds about 14 pt: about 48 pt visible (NFR-22), which leaves the
                // period title room for one line at 320 pt.
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .disabled(date == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// Four total tiles: in one row when there is room (about 500 pt), else 2 × 2. The selected
    /// tile chooses the chart metric.
    private func tiles(_ total: PeriodTotal) -> some View {
        let metrics = StatsMetric.allCases
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                ForEach(metrics, id: \.self) { tile($0, total: total).frame(minWidth: 110) }
            }
            Grid(horizontalSpacing: 20, verticalSpacing: 20) {
                GridRow { tile(metrics[0], total: total); tile(metrics[1], total: total) }
                GridRow { tile(metrics[2], total: total); tile(metrics[3], total: total) }
            }
        }
    }

    private func tile(_ tileMetric: StatsMetric, total: PeriodTotal) -> some View {
        let isSelected = tileMetric == metric
        return Button {
            metric = tileMetric
        } label: {
            VStack(spacing: 4) {
                Text(tileMetric.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(verbatim: StatisticsRules.tileValue(total, metric: tileMetric))
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let unit = StatisticsRules.tileUnit(tileMetric, hasEstimate: total.hasEstimate) {
                    Text(unit)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .background(Self.tileFill, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("statistics.tile.\(tileMetric.rawValue)")
    }

    /// The card colour of tiles and chart.
    private static var tileFill: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    /// The inside of the period in the chosen metric: days of a week or month, months of a year.
    private func chart(_ page: PeriodPage) -> some View {
        let unit = page.period.barComponent
        return VStack(alignment: .leading, spacing: 8) {
            if let caption = StatisticsRules.tileUnit(metric, hasEstimate: page.total.hasEstimate) {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            chartBars(page, unit: unit)
        }
        .padding(12)
        .background(Self.tileFill, in: RoundedRectangle(cornerRadius: 12))
    }

    private func chartBars(_ page: PeriodPage, unit: Calendar.Component) -> some View {
        Chart(page.bars, id: \.interval.start) { bar in
            BarMark(x: .value("Date", bar.interval.start, unit: unit),
                    y: .value("Value", bar.value(metric)))
        }
        .chartXAxis {
            switch page.period {
            case .week:
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.day())
                }
            case .year:
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: StatisticsRules.axisLabel(number, metric: metric))
                    }
                }
            }
        }
        .frame(height: 200)
        .accessibilityIdentifier("statistics.chart")
    }
}

#if DEBUG
#Preview("Week") {
    NavigationStack {
        StatisticsView(page: Fixtures.statisticsPage(.week), bests: Fixtures.statisticsBests(),
                       hasWorkouts: true, period: .constant(.week), metric: .constant(.distance))
    }
}
#Preview("Year") {
    NavigationStack {
        StatisticsView(page: Fixtures.statisticsPage(.year), bests: Fixtures.statisticsBests(),
                       hasWorkouts: true, period: .constant(.year), metric: .constant(.workouts))
    }
}
#Preview("Empty") {
    NavigationStack {
        StatisticsView(page: nil, bests: [], hasWorkouts: false, period: .constant(.week),
                       metric: .constant(.distance))
    }
}
#Preview("Loading") {
    NavigationStack {
        StatisticsView(page: nil, bests: [], hasWorkouts: false, period: .constant(.week),
                       metric: .constant(.distance), isLoading: true)
    }
}
#Preview("Calories on the estimate") {
    let summaries = Fixtures.statisticsCalorieSummaries()
    NavigationStack {
        StatisticsView(
            page: PeriodTotals.page(summaries, period: .month, containing: Fixtures.statisticsNow,
                                    now: Fixtures.statisticsNow, calendar: .current, source: .estimate),
            bests: PersonalBests.compute(summaries, levels: Fixtures.statisticsCalorieLevels(summaries)),
            hasWorkouts: true, period: .constant(.month), metric: .constant(.calories), isLoading: false)
    }
    .environment(\.calorieSource, .estimate)
}
#endif
