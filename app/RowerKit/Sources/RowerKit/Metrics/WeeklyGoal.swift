import Foundation

/// Weekly goal (UC-20 AC1).
public enum WeeklyGoal: Codable, Hashable, Sendable {
    case distance(km: Int)
    case time(minutes: Int)
    case workouts(Int)

    public static let distanceRange = 1...150
    public static let timeRange = 10...900
    public static let workoutsRange = 1...14

    public static let defaultDistance = WeeklyGoal.distance(km: 20)
    public static let defaultTime = WeeklyGoal.time(minutes: 120)
    public static let defaultWorkouts = WeeklyGoal.workouts(3)

    /// The goal value in km, minutes or workouts.
    public var amount: Double {
        switch self {
        case .distance(let km): Double(km)
        case .time(let minutes): Double(minutes)
        case .workouts(let count): Double(count)
        }
    }
}

/// Goals per week: a change applies from the current week on, earlier weeks keep theirs.
public struct WeeklyGoalHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var weekStart: Date
        public var goal: WeeklyGoal?
        public init(weekStart: Date, goal: WeeklyGoal?) {
            self.weekStart = weekStart
            self.goal = goal
        }
    }

    /// Sorted by week start, one entry per week.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries.sorted { $0.weekStart < $1.weekStart }
    }

    /// Sets the goal (`nil` = Off) from the current week on, replacing the entry of this week.
    public mutating func set(_ goal: WeeklyGoal?, now: Date, calendar: Calendar) {
        let start = Self.weekStart(now, calendar)
        if let index = entries.firstIndex(where: { $0.weekStart == start }) {
            entries[index].goal = goal
        } else {
            entries.append(Entry(weekStart: start, goal: goal))
            entries.sort { $0.weekStart < $1.weekStart }
        }
    }

    /// The newest entry at or before the week of `date`; `nil` before the first entry or when Off.
    public func goal(forWeekContaining date: Date, calendar: Calendar) -> WeeklyGoal? {
        let start = Self.weekStart(date, calendar)
        return entries.last { $0.weekStart <= start }?.goal
    }

    public func current(now: Date, calendar: Calendar) -> WeeklyGoal? {
        goal(forWeekContaining: now, calendar: calendar)
    }

    static func weekStart(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }
}

public struct WeeklyProgress: Equatable, Sendable {
    /// Km, minutes or workouts done in the week.
    public var value: Double
    public var goal: Double
    public var met: Bool

    public init(value: Double, goal: Double) {
        self.value = value
        self.goal = goal
        self.met = value >= goal
    }

    /// Progress of the week containing `week` towards `goal`; all workouts of the week count.
    public static func of(_ goal: WeeklyGoal, summaries: [WorkoutSummary], week: Date,
                          calendar: Calendar) -> WeeklyProgress {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: week) else {
            return WeeklyProgress(value: 0, goal: goal.amount)
        }
        let inWeek = summaries.filter { $0.startDate >= interval.start && $0.startDate < interval.end }
        return WeeklyProgress(value: value(goal, inWeek), goal: goal.amount)
    }

    fileprivate static func value(_ goal: WeeklyGoal, _ summaries: [WorkoutSummary]) -> Double {
        switch goal {
        case .distance:
            Double(summaries.reduce(0) { $0 + $1.distanceMeters + ($1.cooldown?.distanceMeters ?? 0) }) / 1000
        case .time:
            summaries.reduce(0) { sum, item in
                let parts = (item.elapsed + (item.cooldown?.elapsed ?? .zero)).components
                return sum + Double(parts.seconds) + Double(parts.attoseconds) / 1e18
            } / 60
        case .workouts: Double(summaries.count)
        }
    }
}

public enum WeeklyStreak {
    /// Streak in weeks (UC-20 AC3). Walks the weeks from the first history entry to the current
    /// one; a week counts when its goal was met, a week without goal or unmet ends the run. The
    /// current week counts only when met and never breaks the run. `longest` includes the current run.
    public static func compute(summaries: [WorkoutSummary], history: WeeklyGoalHistory, now: Date,
                               calendar: Calendar) -> (current: Int, longest: Int) {
        guard let first = history.entries.first else { return (0, 0) }
        let currentStart = WeeklyGoalHistory.weekStart(now, calendar)
        var byWeek: [Date: [WorkoutSummary]] = [:]
        for summary in summaries where summary.startDate >= first.weekStart {
            byWeek[WeeklyGoalHistory.weekStart(summary.startDate, calendar), default: []].append(summary)
        }
        var run = 0
        var longest = 0
        var week = first.weekStart
        while week <= currentStart {
            let isCurrent = week == currentStart
            let met = history.goal(forWeekContaining: week, calendar: calendar).map {
                WeeklyProgress(value: WeeklyProgress.value($0, byWeek[week] ?? []), goal: $0.amount).met
            } ?? false
            if met {
                run += 1
                longest = max(longest, run)
            } else if !isCurrent {
                run = 0
            }
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week), next > week else { break }
            week = next
        }
        return (run, longest)
    }
}
