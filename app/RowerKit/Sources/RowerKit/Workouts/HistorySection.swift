import Foundation

/// One calendar week of the History list (UC-17 AC1).
public struct HistorySection: Equatable, Sendable {
    public var interval: DateInterval
    public var totalDistance: Int
    public var items: [WorkoutSummary]

    public init(interval: DateInterval, totalDistance: Int, items: [WorkoutSummary]) {
        self.interval = interval
        self.totalDistance = totalDistance
        self.items = items
    }

    /// Groups the workouts of `type` (`all` keeps every workout) by calendar week (the calendar
    /// decides the first weekday); sections and items are sorted newest first.
    ///
    /// Callers run this once per data or filter change, not per render (NFR-04). Input sorted
    /// by date (as the store returns it) needs one calendar lookup per week, not per workout.
    public static func group(_ summaries: [WorkoutSummary], type: WorkoutType = .all,
                             calendar: Calendar = .current) -> [HistorySection] {
        var byWeek: [Date: [WorkoutSummary]] = [:]
        var intervals: [Date: DateInterval] = [:]
        var lastWeek: DateInterval?
        for summary in summaries where type == .all || WorkoutType.of(summary.target) == type {
            let week: DateInterval
            if let lastWeek, summary.startDate >= lastWeek.start, summary.startDate < lastWeek.end {
                week = lastWeek
            } else {
                guard let found = calendar.dateInterval(of: .weekOfYear, for: summary.startDate) else { continue }
                week = found
                lastWeek = found
                intervals[found.start] = found
            }
            byWeek[week.start, default: []].append(summary)
        }
        return byWeek.keys.sorted(by: >).map { start in
            let items = byWeek[start, default: []].sorted { $0.startDate > $1.startDate }
            return HistorySection(interval: intervals[start]!, totalDistance: items.reduce(0) { $0 + $1.distanceMeters },
                                  items: items)
        }
    }
}
