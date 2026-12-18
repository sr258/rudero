import Foundation

/// Totals of one workout (UC-16 AC1).
public struct WorkoutSummary: Codable, Equatable, Sendable {
    public var id: UUID
    public var startDate: Date
    public var target: SessionTarget?
    public var targetReached: Bool
    public var elapsed: Duration
    public var distanceMeters: Int
    public var strokes: Int
    public var calories: Int
    /// 500 × elapsed / distance; `nil` at 0 m.
    public var averagePace: Duration?
    public var averageSPM: Int?
    public var maxSPM: Int?
    public var averageHR: Int?
    public var maxHR: Int?
    /// Cooldown after the result, stored apart from it; `nil` = no cooldown (UC-08 AC8).
    public var cooldown: CooldownSummary?
    /// Heart rate estimate of the workout part (UC-31); `nil` when no second used the formula.
    public var estimatedCalories: Int?
    /// The calorie source in effect at Start; `nil` for workouts recorded before UC-31 (= console).
    public var calorieSource: CalorieSource?

    public init(id: UUID, startDate: Date, target: SessionTarget?, targetReached: Bool,
                elapsed: Duration, distanceMeters: Int, strokes: Int, calories: Int,
                averagePace: Duration?, averageSPM: Int?, maxSPM: Int?, averageHR: Int?, maxHR: Int?,
                cooldown: CooldownSummary? = nil, estimatedCalories: Int? = nil,
                calorieSource: CalorieSource? = nil) {
        self.id = id
        self.startDate = startDate
        self.target = target
        self.targetReached = targetReached
        self.elapsed = elapsed
        self.distanceMeters = distanceMeters
        self.strokes = strokes
        self.calories = calories
        self.averagePace = averagePace
        self.averageSPM = averageSPM
        self.maxSPM = maxSPM
        self.averageHR = averageHR
        self.maxHR = maxHR
        self.cooldown = cooldown
        self.estimatedCalories = estimatedCalories
        self.calorieSource = calorieSource
    }

    /// Summary of an ended session.
    public static func make(id: UUID, startDate: Date, result: SessionResult,
                            samples: [WorkoutSample]) -> WorkoutSummary {
        make(id: id, startDate: startDate, target: result.target, targetReached: result.targetReached,
             elapsed: result.elapsed, distanceMeters: result.distanceMeters, strokes: result.strokes,
             calories: result.calories, estimatedCalories: result.estimatedCalories,
             calorieSource: result.calorieSource, samples: samples)
    }

    /// Summary of a running session for checkpoints (`targetReached` is false). It keeps the session's
    /// calorie source, so a recovered workout counts as it was rowed; the estimate is stored only when
    /// a recorded second had a heart rate the formula uses (UC-31 AC4: no estimate otherwise).
    public static func make(id: UUID, startDate: Date, snapshot: SessionSnapshot, target: SessionTarget?,
                            samples: [WorkoutSample]) -> WorkoutSummary {
        let usedFormula = samples.contains { ($0.hr ?? 0) >= CalorieEstimate.minimumHeartRate }
        return make(id: id, startDate: startDate, target: target, targetReached: false,
                    elapsed: snapshot.elapsed, distanceMeters: snapshot.distanceMeters, strokes: snapshot.strokes,
                    calories: snapshot.calories, estimatedCalories: usedFormula ? snapshot.estimatedCalories : nil,
                    calorieSource: snapshot.calorieSource, samples: samples)
    }

    private static func make(id: UUID, startDate: Date, target: SessionTarget?, targetReached: Bool,
                             elapsed: Duration, distanceMeters: Int, strokes: Int, calories: Int,
                             estimatedCalories: Int?, calorieSource: CalorieSource?,
                             samples: [WorkoutSample]) -> WorkoutSummary {
        let spms = activeSPM(samples)
        let hrs = samples.compactMap(\.hr)
        var pace: Duration?
        if distanceMeters > 0 { pace = elapsed * 500 / distanceMeters }
        return WorkoutSummary(
            id: id, startDate: startDate, target: target, targetReached: targetReached,
            elapsed: elapsed, distanceMeters: distanceMeters, strokes: strokes, calories: calories,
            averagePace: pace, averageSPM: mean(spms), maxSPM: spms.max(),
            averageHR: mean(hrs), maxHR: hrs.max(),
            estimatedCalories: estimatedCalories, calorieSource: calorieSource)
    }
}

/// Stroke rates that count for averages and maxima (UC-16 AC1: SPM > 0).
func activeSPM<C: Collection<WorkoutSample>>(_ samples: C) -> [Int] {
    samples.compactMap(\.spm).filter { $0 > 0 }
}

func mean(_ values: [Int]) -> Int? {
    guard !values.isEmpty else { return nil }
    return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
}
