import Foundation

/// One heart rate reading for Apple Health.
public struct HeartRatePoint: Sendable, Equatable {
    public var date: Date
    public var bpm: Int

    public init(date: Date, bpm: Int) {
        self.date = date
        self.bpm = bpm
    }
}

/// What a saved workout contributes to Apple Health (UC-22 AC2). Times follow the TCX/FIT export:
/// sample offsets are workout seconds, so pauses collapse and the workout ends at start + elapsed.
public struct HealthWorkoutData: Sendable, Equatable {
    public var start: Date
    public var end: Date
    /// Active energy in kcal of the chosen source; `nil` at 0.
    public var energyKcal: Int?
    /// Rowing distance in meters; `nil` at 0 m.
    public var distanceMeters: Int?
    public var heartRates: [HeartRatePoint]

    public init(start: Date, end: Date, energyKcal: Int?, distanceMeters: Int?, heartRates: [HeartRatePoint]) {
        self.start = start
        self.end = end
        self.energyKcal = energyKcal
        self.distanceMeters = distanceMeters
        self.heartRates = heartRates
    }

    /// A cooldown (`summary.cooldown`) extends the workout: its time, calories and distance are added,
    /// and its heart rate points follow the workout (UC-22 AC2).
    public static func make(summary: WorkoutSummary, samples: [WorkoutSample],
                            cooldownSamples: [WorkoutSample] = [],
                            source: CalorieSource = .console) -> HealthWorkoutData {
        let start = summary.startDate
        func seconds(_ d: Duration) -> Double {
            let c = d.components
            return max(0, Double(c.seconds) + Double(c.attoseconds) / 1e18)
        }
        let workoutElapsed = seconds(summary.elapsed)
        let cooldown = summary.cooldown
        let elapsed = workoutElapsed + seconds(cooldown?.elapsed ?? .zero)
        // Points outside start…end or without a reading are dropped: one invalid sample would make
        // HealthKit reject the whole heart rate batch.
        let workoutPoints = samples.compactMap { s -> HeartRatePoint? in
            guard let bpm = s.hr, bpm > 0, s.t >= 0, Double(s.t) <= workoutElapsed else { return nil }
            return HeartRatePoint(date: start.addingTimeInterval(TimeInterval(s.t)), bpm: bpm)
        }
        let cooldownPoints = cooldown == nil ? [] : cooldownSamples.compactMap { s -> HeartRatePoint? in
            let offset = workoutElapsed + Double(s.t)
            guard let bpm = s.hr, bpm > 0, s.t >= 0, offset <= elapsed else { return nil }
            return HeartRatePoint(date: start.addingTimeInterval(offset), bpm: bpm)
        }
        let heartRates = workoutPoints + cooldownPoints
        let calories = CalorieDisplay.whole(summary, source: source).kcal
        let distance = summary.distanceMeters + (cooldown?.distanceMeters ?? 0)
        return HealthWorkoutData(
            start: start, end: start.addingTimeInterval(elapsed),
            energyKcal: calories > 0 ? calories : nil,
            distanceMeters: distance > 0 ? distance : nil,
            heartRates: heartRates)
    }
}
