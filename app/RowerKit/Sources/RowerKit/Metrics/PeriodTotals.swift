import Foundation

/// Period of the statistics totals (UC-19 AC1).
public enum StatsPeriod: String, CaseIterable, Sendable {
    case week, month, year

    /// The calendar component of one period.
    public var component: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The calendar component of one bar inside a period: days of a week or month, months of a year.
    public var barComponent: Calendar.Component {
        switch self {
        case .week, .month: .day
        case .year: .month
        }
    }
}

/// Metric of the statistics chart (UC-19 AC1).
public enum StatsMetric: String, CaseIterable, Sendable {
    case distance, time, workouts, calories
}

/// Totals of all workouts in one calendar interval.
public struct PeriodTotal: Equatable, Sendable {
    public var interval: DateInterval
    public var distanceMeters: Int
    public var seconds: Double
    public var workouts: Int
    public var calories: Int
    /// `true` when any summed workout part used its heart rate estimate ("(est.)" marker).
    public var hasEstimate: Bool

    public init(interval: DateInterval, distanceMeters: Int = 0, seconds: Double = 0,
                workouts: Int = 0, calories: Int = 0, hasEstimate: Bool = false) {
        self.hasEstimate = hasEstimate
        self.interval = interval
        self.distanceMeters = distanceMeters
        self.seconds = seconds
        self.workouts = workouts
        self.calories = calories
    }

    /// The chart value in the unit of the metric: km, hours, count, kcal.
    public func value(_ metric: StatsMetric) -> Double {
        switch metric {
        case .distance: Double(distanceMeters) / 1000
        case .time: seconds / 3600
        case .workouts: Double(workouts)
        case .calories: Double(calories)
        }
    }

    mutating func add(_ summary: WorkoutSummary, source: CalorieSource) {
        // The cooldown counts in the totals, not in the workout count (UC-19 AC1).
        distanceMeters += summary.distanceMeters + (summary.cooldown?.distanceMeters ?? 0)
        seconds += summary.elapsed.asSeconds + (summary.cooldown?.elapsed.asSeconds ?? 0)
        workouts += 1
        let shown = CalorieDisplay.whole(summary, source: source)
        calories += shown.kcal
        hasEstimate = hasEstimate || shown.isEstimate
    }
}

/// One shown period of the Statistics tab: its totals, the bars inside it, and where the
/// previous/next buttons lead (`nil` at the bounds).
public struct PeriodPage: Equatable, Sendable {
    public var period: StatsPeriod
    public var total: PeriodTotal
    public var bars: [PeriodTotal]
    /// A date inside the previous period, `nil` in the first workout's period.
    public var previous: Date?
    /// A date inside the next period, `nil` in the current period.
    public var next: Date?

    public var interval: DateInterval { total.interval }
}

public enum PeriodTotals {
    /// The period of the given type that contains `date`.
    public static func interval(_ period: StatsPeriod, containing date: Date, calendar: Calendar) -> DateInterval? {
        calendar.dateInterval(of: period.component, for: date)
    }

    /// The bounds of navigation: the first workout's period (or the current one without earlier
    /// workouts) through the current period.
    public static func bounds(_ summaries: [WorkoutSummary], period: StatsPeriod, now: Date,
                              calendar: Calendar) -> (first: DateInterval, current: DateInterval)? {
        guard let current = interval(period, containing: now, calendar: calendar) else { return nil }
        guard let earliest = summaries.map(\.startDate).min(), earliest < current.start,
              let first = interval(period, containing: earliest, calendar: calendar) else {
            return (current, current)
        }
        return (first, current)
    }

    /// Totals of all workouts that start inside `interval`.
    public static func total(_ summaries: [WorkoutSummary], in interval: DateInterval,
                             source: CalorieSource = .console) -> PeriodTotal {
        var total = PeriodTotal(interval: interval)
        for summary in summaries where contains(interval, summary.startDate) { total.add(summary, source: source) }
        return total
    }

    /// The bars inside a period, oldest first: a week as 7 days, a month as its days, a year as
    /// 12 months; empty ones are 0.
    public static func bars(_ summaries: [WorkoutSummary], period: StatsPeriod, in interval: DateInterval,
                            calendar: Calendar, source: CalorieSource = .console) -> [PeriodTotal] {
        var bars: [PeriodTotal] = []
        var start = interval.start
        while start < interval.end, let bar = calendar.dateInterval(of: period.barComponent, for: start) {
            bars.append(PeriodTotal(interval: bar))
            start = bar.end
        }
        for summary in summaries where contains(interval, summary.startDate) {
            guard let index = bars.firstIndex(where: { contains($0.interval, summary.startDate) }) else { continue }
            bars[index].add(summary, source: source)
        }
        return bars
    }

    /// The page of the period containing `date`, clamped to the bounds (first workout's period …
    /// current period). Call on data or navigation changes, not per render.
    public static func page(_ summaries: [WorkoutSummary], period: StatsPeriod, containing date: Date,
                            now: Date, calendar: Calendar, source: CalorieSource = .console) -> PeriodPage? {
        guard let bounds = bounds(summaries, period: period, now: now, calendar: calendar) else { return nil }
        let (first, current) = bounds
        let shown: DateInterval
        if date < first.start {
            shown = first
        } else if date >= current.start {
            shown = current
        } else {
            guard let inside = interval(period, containing: date, calendar: calendar) else { return nil }
            shown = inside
        }
        let inShown = summaries.filter { contains(shown, $0.startDate) }
        return PeriodPage(
            period: period, total: total(inShown, in: shown, source: source),
            bars: bars(inShown, period: period, in: shown, calendar: calendar, source: source),
            previous: shown.start > first.start ? shown.start.addingTimeInterval(-1) : nil,
            next: shown.start < current.start ? shown.end : nil)
    }

    private static func contains(_ interval: DateInterval, _ date: Date) -> Bool {
        date >= interval.start && date < interval.end
    }
}

private extension Duration {
    /// Whole and fractional seconds as a double.
    var asSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
