import Foundation

/// What a personal best is kept for: a target and the resistance level the workout was rowed on
/// (`nil`: no level, manual rower or no samples). UC-19 AC2.
public struct BestKey: Hashable, Sendable {
    public var target: SessionTarget
    public var level: Int?
    /// Set only for calorie targets: console and estimate bests are kept apart (UC-31 AC5).
    public var calorieSource: CalorieSource?

    public init(target: SessionTarget, level: Int?, calorieSource: CalorieSource? = nil) {
        self.target = target
        self.level = level
        self.calorieSource = calorieSource
    }

    /// The key of a saved workout; workouts from before UC-31 count as console.
    public static func of(_ summary: WorkoutSummary, target: SessionTarget, level: Int?) -> BestKey {
        var isCalories = false
        if case .calories = target { isCalories = true }
        return BestKey(target: target, level: level,
                       calorieSource: isCalories ? (summary.calorieSource ?? .console) : nil)
    }

    /// Distance, calories and strokes rank by the lowest time, a time target by the highest distance.
    public var isTimeTarget: Bool {
        if case .time = target { return true }
        return false
    }

    /// `true` for the targets that count (time, distance, calories, strokes; custom values included).
    public static func counts(_ target: SessionTarget?) -> Bool {
        switch target {
        case .time, .distance, .calories, .strokes: true
        default: false
        }
    }

    /// `true` if `a` is strictly better than `b` under this key.
    public func isBetter(_ a: WorkoutSummary, than b: WorkoutSummary) -> Bool {
        isTimeTarget ? a.distanceMeters > b.distanceMeters : a.elapsed < b.elapsed
    }

    /// Distance, time, calories, strokes; then the target value; then the level (`nil` first).
    public static func areInIncreasingOrder(_ a: BestKey, _ b: BestKey) -> Bool {
        let (rankA, valueA) = order(a.target), (rankB, valueB) = order(b.target)
        if rankA != rankB { return rankA < rankB }
        if valueA != valueB { return valueA < valueB }
        if a.level != b.level { return (a.level ?? Int.min) < (b.level ?? Int.min) }
        return (a.calorieSource == .estimate ? 1 : 0) < (b.calorieSource == .estimate ? 1 : 0)
    }

    private static func order(_ target: SessionTarget) -> (Int, Int) {
        switch target {
        case .distance(let meters): (0, meters)
        case .time(let seconds): (1, seconds)
        case .calories(let value): (2, value)
        case .strokes(let value): (3, value)
        default: (4, 0)
        }
    }
}

public struct PersonalBest: Equatable, Sendable {
    public var key: BestKey
    /// The current best (the first progression entry).
    public var best: WorkoutSummary
    /// Every workout that set a new best at its time, newest first.
    public var progression: [WorkoutSummary]
}

public enum PersonalBests {
    /// Achieved bests per target and level, sorted (see `BestKey.areInIncreasingOrder`). Only saved
    /// workouts with a time, distance, calories or strokes target that was reached count; a tie
    /// keeps the earlier workout. A workout id missing from `levels` has level `nil`.
    public static func compute(_ summaries: [WorkoutSummary], levels: [UUID: Int]) -> [PersonalBest] {
        var groups: [BestKey: [WorkoutSummary]] = [:]
        for summary in summaries where summary.targetReached {
            guard let target = summary.target, BestKey.counts(target) else { continue }
            groups[BestKey.of(summary, target: target, level: levels[summary.id]), default: []].append(summary)
        }
        return groups.keys.sorted(by: BestKey.areInIncreasingOrder).compactMap { key in
            let progression = progression(key, in: groups[key] ?? [])
            guard let best = progression.first else { return nil }
            return PersonalBest(key: key, best: best, progression: progression)
        }
    }

    private static func progression(_ key: BestKey, in summaries: [WorkoutSummary]) -> [WorkoutSummary] {
        var result: [WorkoutSummary] = []
        for summary in summaries.sorted(by: { $0.startDate < $1.startDate })
        where result.last.map({ key.isBetter(summary, than: $0) }) ?? true {
            result.append(summary)
        }
        return result.reversed()
    }

    /// `true` if `summary` (rowed on `level`) reached a counting target and is strictly better
    /// than every other workout with the same target and level in `saved` (or the first one).
    /// `saved` may contain `summary`.
    public static func isNewBest(_ summary: WorkoutSummary, level: Int?, among saved: [WorkoutSummary],
                                 levels: [UUID: Int]) -> Bool {
        guard summary.targetReached, let target = summary.target, BestKey.counts(target) else { return false }
        let key = BestKey.of(summary, target: target, level: level)
        return !saved.contains {
            $0.id != summary.id && $0.target == target && $0.targetReached && levels[$0.id] == level
                && BestKey.of($0, target: target, level: level) == key
                && !key.isBetter(summary, than: $0)
        }
    }
}
