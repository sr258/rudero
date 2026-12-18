import Foundation
import RowerKit

/// What Home shows of the weekly goal (UC-20 AC2, AC4, AC5).
enum WeeklyGoalHome: Equatable {
    case hidden
    case setButton
    /// A goal is set but the store is not open yet: the card shows a progress view (NFR-24).
    case loading
    case ring(progress: WeeklyProgress, goal: WeeklyGoal, streak: Int, longest: Int)

    /// The home rule: nothing when hidden, the "Set weekly goal" button without a goal, else the
    /// ring of the current week with the streak. `summaries` is the current list (demo examples
    /// in demo mode, UC-20 AC6). Until `summariesLoaded` (store not open yet) a goal shows
    /// `.loading` instead of a ring computed from no workouts (NFR-24, S09c Decision 14).
    static func state(history: WeeklyGoalHistory, showOnHome: Bool, summaries: [WorkoutSummary],
                      summariesLoaded: Bool = true, now: Date, calendar: Calendar) -> WeeklyGoalHome {
        guard showOnHome else { return .hidden }
        guard let goal = history.current(now: now, calendar: calendar) else { return .setButton }
        guard summariesLoaded else { return .loading }
        let progress = WeeklyProgress.of(goal, summaries: summaries, week: now, calendar: calendar)
        let streak = WeeklyStreak.compute(summaries: summaries, history: history, now: now, calendar: calendar)
        return .ring(progress: progress, goal: goal, streak: streak.current, longest: streak.longest)
    }

    /// "12.4 of 20 km", "95 of 120 min", "2 of 3 workouts". The value is cut, not rounded, so an
    /// unmet goal never reads as reached.
    static func ringText(progress: WeeklyProgress, goal: WeeklyGoal, locale: Locale = .current) -> String {
        func number(_ value: Double, digits: Int) -> String {
            let factor = pow(10, Double(digits))
            let cut = (value * factor).rounded(.down) / factor
            return cut.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
        }
        switch goal {
        case .distance(let km):
            let done = number(progress.value, digits: 1)
            return String(localized: "\(done) of \(km) km")
        case .time(let minutes):
            let done = number(progress.value, digits: 0)
            return String(localized: "\(done) of \(minutes) min")
        case .workouts(let count):
            let done = Int(progress.value)
            return count == 1 ? String(localized: "\(done) of 1 workout")
                              : String(localized: "\(done) of \(count) workouts")
        }
    }

    /// The streak on two lines when one does not fit: "3 weeks" (beside the flame) and "Longest: 5".
    static func streakLines(streak: Int, longest: Int) -> (streak: String, longest: String) {
        (String(localized: "\(streak) weeks"), String(localized: "Longest: \(longest)"))
    }

    /// The streak line is shown once a streak has existed.
    static func showsStreak(longest: Int) -> Bool { longest > 0 }
}

/// The goal type chosen in Settings (UC-20 AC1).
enum WeeklyGoalKind: CaseIterable, Hashable {
    case off, distance, time, workouts

    init(_ goal: WeeklyGoal?) {
        switch goal {
        case nil: self = .off
        case .distance?: self = .distance
        case .time?: self = .time
        case .workouts?: self = .workouts
        }
    }

    /// The goal with its default value; `nil` for Off.
    var defaultGoal: WeeklyGoal? {
        switch self {
        case .off: nil
        case .distance: .defaultDistance
        case .time: .defaultTime
        case .workouts: .defaultWorkouts
        }
    }

    var range: ClosedRange<Int> {
        switch self {
        case .off: 0...0
        case .distance: WeeklyGoal.distanceRange
        case .time: WeeklyGoal.timeRange
        case .workouts: WeeklyGoal.workoutsRange
        }
    }

    var step: Int { self == .time ? 10 : 1 }

    /// The four quick values of the goal dialog (UC-20 AC1).
    var quickValues: [Int] {
        switch self {
        case .off: []
        case .distance: [10, 15, 20, 30]
        case .time: [60, 120, 180, 300]
        case .workouts: [2, 3, 4, 5]
        }
    }

    /// `value` moved by one step (`direction` -1 / +1), clamped to the range.
    func stepped(_ value: Int, direction: Int) -> Int {
        min(max(value + direction * step, range.lowerBound), range.upperBound)
    }

    /// The goal of this type with `value`, clamped to the range.
    func goal(value: Int) -> WeeklyGoal? {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        switch self {
        case .off: return nil
        case .distance: return .distance(km: clamped)
        case .time: return .time(minutes: clamped)
        case .workouts: return .workouts(clamped)
        }
    }
}

extension WeeklyGoal {
    /// "20 km", "120 min", "3 workouts", "1 workout"; "Off" for no goal (Settings row, UC-20 AC1).
    static func text(_ goal: WeeklyGoal?) -> String {
        switch goal {
        case nil: String(localized: "Off")
        case .distance(let km)?: String(localized: "\(km) km")
        case .time(let minutes)?: String(localized: "\(minutes) min")
        case .workouts(let count)?: String(localized: "\(count) workouts")
        }
    }

    /// The number in the goal, as the stepper edits it.
    var intValue: Int {
        switch self {
        case .distance(let km): km
        case .time(let minutes): minutes
        case .workouts(let count): count
        }
    }
}

/// `UserDefaults` keys and access of the weekly goal (standard domain, so "Delete all data" wipes them).
enum WeeklyGoalStorage {
    static let historyKey = "weeklyGoal.history"
    static let showOnHomeKey = "weeklyGoal.showOnHome"

    static func decode(_ data: Data) -> WeeklyGoalHistory {
        (try? JSONDecoder().decode(WeeklyGoalHistory.self, from: data)) ?? WeeklyGoalHistory()
    }

    static func encode(_ history: WeeklyGoalHistory) -> Data {
        (try? JSONEncoder().encode(history)) ?? Data()
    }

    /// `history` after setting `goal` from the current week on, encoded for storage.
    static func setting(_ goal: WeeklyGoal?, in data: Data, now: Date = Date(),
                        calendar: Calendar = .current) -> Data {
        var history = decode(data)
        history.set(goal, now: now, calendar: calendar)
        return encode(history)
    }
}
