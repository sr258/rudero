import Foundation
import RowerKit
import SwiftUI

/// Text and calendar rules of the Statistics tab (UC-19), kept out of the views so they can be
/// unit tested.
enum StatisticsRules {
    /// Result of a personal best: a time target shows the distance ("7,512 m"), the others the
    /// time ("8:12.3").
    static func resultText(_ best: WorkoutSummary, key: BestKey, locale: Locale = .current) -> String {
        if !key.isTimeTarget { return timeWithTenths(best.elapsed) }
        return String(localized: "\(LiveMetric.formatCount(best.distanceMeters, locale: locale)) m")
    }

    /// `m:ss.t`, or `h:mm:ss.t` from one hour on; the tenth is rounded down like the clocks do.
    static func timeWithTenths(_ duration: Duration) -> String {
        let parts = duration.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        let tenths = Int((max(0, seconds) * 10).rounded(.down)) % 10
        return "\(LiveMetric.formatTime(duration)).\(tenths)"
    }

    /// The target in words: "2,500 m", "30 min" (whole minutes, else "1:30"), "300 kcal", "800 strokes".
    static func targetLabel(_ target: SessionTarget, calorieSource: CalorieSource? = nil,
                            locale: Locale = .current) -> String {
        switch target {
        case .time(let seconds):
            if seconds % 60 == 0 { return String(localized: "\(seconds / 60) min", locale: locale) }
            return LiveMetric.formatTime(.seconds(seconds))
        case .distance(let meters): return String(localized: "\(LiveMetric.formatCount(meters, locale: locale)) m", locale: locale)
        case .calories(let kcal):
            return CalorieText.amountText(kcal, isEstimate: calorieSource == .estimate, locale: locale)
        case .strokes(let count): return String(localized: "\(LiveMetric.formatCount(count, locale: locale)) strokes", locale: locale)
        case .intervals, .program: return ""
        }
    }

    /// Row title of a best: "2,500 m · Level 10", or just the target without a level (UC-19 AC2).
    static func title(_ key: BestKey, locale: Locale = .current) -> String {
        let target = targetLabel(key.target, calorieSource: key.calorieSource, locale: locale)
        guard let level = key.level else { return target }
        return String(localized: "\(target) · Level \(level)", locale: locale)
    }

    /// The type headers of the personal best list.
    enum BestGroup: CaseIterable {
        case distance, time, calories, strokes

        var title: LocalizedStringKey {
            switch self {
            case .distance: "Distance"
            case .time: "Time"
            case .calories: "Calories"
            case .strokes: "Strokes"
            }
        }

        static func of(_ target: SessionTarget) -> BestGroup? {
            switch target {
            case .distance: .distance
            case .time: .time
            case .calories: .calories
            case .strokes: .strokes
            case .intervals, .program: nil
            }
        }
    }

    /// The bests under their type headers, only non-empty groups, order kept.
    static func groups(_ bests: [PersonalBest]) -> [(group: BestGroup, bests: [PersonalBest])] {
        BestGroup.allCases.compactMap { group in
            let members = bests.filter { BestGroup.of($0.key.target) == group }
            return members.isEmpty ? nil : (group, members)
        }
    }

    /// Title of the shown period: a week as its day range ("23–29 Nov 2026"), a month by name
    /// ("November 2026"), a year ("2026").
    static func periodTitle(_ interval: DateInterval, period: StatsPeriod, calendar: Calendar = .current,
                            locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch period {
        case .week:
            let last = interval.end.addingTimeInterval(-1)
            let range = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .day().month(.abbreviated).year()
            return (interval.start..<last).formatted(range)
        case .month:
            style = style.month(.wide).year()
        case .year:
            style = style.year()
        }
        return interval.start.formatted(style)
    }

    /// The title on two lines for narrow widths: a week as "29 Dec 2025 –" and "4 Jan 2026"; other
    /// periods stay one line.
    static func periodTitleLines(_ interval: DateInterval, period: StatsPeriod, calendar: Calendar = .current,
                                 locale: Locale = .current) -> [String] {
        guard period == .week else { return [periodTitle(interval, period: period, calendar: calendar, locale: locale)] }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated).year()
        let last = interval.end.addingTimeInterval(-1)
        return [interval.start.formatted(style) + " \u{2013}", last.formatted(style)]
    }

    /// Large value of a total tile: km with one decimal, time as h:mm, workouts, kcal.
    static func tileValue(_ total: PeriodTotal, metric: StatsMetric, locale: Locale = .current) -> String {
        switch metric {
        case .distance:
            return total.value(.distance).formatted(.number.precision(.fractionLength(1)).locale(locale))
        case .time:
            return hoursMinutes(seconds: Double(total.seconds))
        case .workouts:
            return LiveMetric.formatCount(total.workouts, locale: locale)
        case .calories:
            return LiveMetric.formatCount(total.calories, locale: locale)
        }
    }

    /// h:mm of a duration, minutes truncated.
    static func hoursMinutes(seconds: Double) -> String {
        let minutes = Int(max(0, seconds) / 60)
        let rest = minutes % 60
        return "\(minutes / 60):\(rest < 10 ? "0" : "")\(rest)"
    }

    /// Chart axis label of a value in the unit of `StatsMetric.value`: time (hours) as h:mm like
    /// its tile, the others as plain numbers.
    static func axisLabel(_ value: Double, metric: StatsMetric, locale: Locale = .current) -> String {
        metric == .time
            ? hoursMinutes(seconds: (value * 3600).rounded())
            : value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// Unit below a tile value; `nil` for the workout count, whose title says it.
    static func tileUnit(_ metric: StatsMetric, hasEstimate: Bool = false) -> LocalizedStringKey? {
        switch metric {
        case .distance: "km"
        case .time: "h:mm"
        case .workouts: nil
        case .calories: CalorieText.unitKey(hasEstimate)
        }
    }
}
