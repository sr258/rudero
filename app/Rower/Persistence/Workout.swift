import Foundation
import RowerKit
import SwiftData

/// Lifecycle of a stored workout (S04 Decision 9).
enum WorkoutStatus: String, Sendable {
    /// Checkpointed while the session runs; recoverable after a crash.
    case recording
    /// The session ended and the summary shows; not saved yet.
    case ended
    /// Saved by the user; shown in History.
    case saved
}

extension RowerSchemaV1 {
    /// One workout as stored in schemas V1 and V2. Frozen: only the migration plan and the
    /// migration tests use it; the app works with `RowerSchemaV4.Workout`.
    @Model final class Workout {
        var id = UUID()
        var startDate = Date.distantPast
        var statusRaw = WorkoutStatus.recording.rawValue
        /// `WorkoutType` raw value, so History can filter without decoding the target.
        var typeRaw = WorkoutType.justRow.rawValue
        /// JSON-encoded `SessionTarget`; `nil` for Just row.
        var targetData: Data?
        var targetReached = false
        var elapsedSeconds = 0.0
        var distanceMeters = 0
        var strokes = 0
        var calories = 0
        var averagePaceSeconds: Double?
        var averageSPM: Int?
        var maxSPM: Int?
        var averageHR: Int?
        var maxHR: Int?
        /// `WorkoutSampleCodec` JSON of the 1 Hz samples.
        @Attribute(.externalStorage) var samplesData: Data?
        var updatedAt = Date.distantPast

        init() {}
    }
}

extension RowerSchemaV3 {
    /// One workout as stored in schema V3 (ADR 0007: the cooldown columns). Frozen: only the
    /// migration plan and the migration tests use it; the app works with `RowerSchemaV4.Workout`.
    @Model final class Workout {
        var id = UUID()
        var startDate = Date.distantPast
        var statusRaw = WorkoutStatus.recording.rawValue
        /// `WorkoutType` raw value, so History can filter without decoding the target.
        var typeRaw = WorkoutType.justRow.rawValue
        /// JSON-encoded `SessionTarget`; `nil` for Just row.
        var targetData: Data?
        var targetReached = false
        var elapsedSeconds = 0.0
        var distanceMeters = 0
        var strokes = 0
        var calories = 0
        var averagePaceSeconds: Double?
        var averageSPM: Int?
        var maxSPM: Int?
        var averageHR: Int?
        var maxHR: Int?
        /// `WorkoutSampleCodec` JSON of the 1 Hz samples.
        @Attribute(.externalStorage) var samplesData: Data?
        var updatedAt = Date.distantPast
        /// Cooldown after the result (UC-08 AC8); all `nil` without a cooldown.
        var cooldownSeconds: Double?
        var cooldownDistanceMeters: Int?
        var cooldownStrokes: Int?
        var cooldownCalories: Int?
        /// `WorkoutSampleCodec` JSON of the cooldown samples (t = cooldown seconds).
        @Attribute(.externalStorage) var cooldownSamplesData: Data?

        init() {}
    }
}

extension RowerSchemaV4 {
    /// One workout. ADR 0002: every property has a default, no unique constraints, no
    /// relationships. Summary values are scalar columns so History never loads the samples.
    /// V3 (ADR 0007) added the cooldown columns (`cooldownSeconds == nil` means no cooldown);
    /// V4 (ADR 0008) adds the heart rate calorie estimate next to the console value.
    @Model final class Workout {
        var id = UUID()
        var startDate = Date.distantPast
        var statusRaw = WorkoutStatus.recording.rawValue
        /// `WorkoutType` raw value, so History can filter without decoding the target.
        var typeRaw = WorkoutType.justRow.rawValue
        /// JSON-encoded `SessionTarget`; `nil` for Just row.
        var targetData: Data?
        var targetReached = false
        var elapsedSeconds = 0.0
        var distanceMeters = 0
        var strokes = 0
        var calories = 0
        var averagePaceSeconds: Double?
        var averageSPM: Int?
        var maxSPM: Int?
        var averageHR: Int?
        var maxHR: Int?
        /// `WorkoutSampleCodec` JSON of the 1 Hz samples.
        @Attribute(.externalStorage) var samplesData: Data?
        var updatedAt = Date.distantPast
        /// Cooldown after the result (UC-08 AC8); all `nil` without a cooldown.
        var cooldownSeconds: Double?
        var cooldownDistanceMeters: Int?
        var cooldownStrokes: Int?
        var cooldownCalories: Int?
        /// `WorkoutSampleCodec` JSON of the cooldown samples (t = cooldown seconds).
        @Attribute(.externalStorage) var cooldownSamplesData: Data?
        /// Heart rate estimate of the workout and of the cooldown (UC-31); `nil` without one.
        var estimatedCalories: Int?
        var cooldownEstimatedCalories: Int?
        /// `CalorieSource` raw value at Start; `nil` for workouts recorded before V4 (= console).
        var calorieSourceRaw: String?

        init() {}
    }
}

// MARK: - Workout ↔ WorkoutSummary

extension Workout {
    var status: WorkoutStatus {
        get { WorkoutStatus(rawValue: statusRaw) ?? .recording }
        set { statusRaw = newValue.rawValue }
    }

    var summary: WorkoutSummary { summary(decoder: JSONDecoder()) }

    /// Lists pass one decoder for all rows instead of creating one per workout (NFR-04).
    func summary(decoder: JSONDecoder) -> WorkoutSummary {
        WorkoutSummary(
            id: id, startDate: startDate,
            target: targetData.flatMap { try? decoder.decode(SessionTarget.self, from: $0) },
            targetReached: targetReached, elapsed: .seconds(elapsedSeconds),
            distanceMeters: distanceMeters, strokes: strokes, calories: calories,
            averagePace: averagePaceSeconds.map { .seconds($0) },
            averageSPM: averageSPM, maxSPM: maxSPM, averageHR: averageHR, maxHR: maxHR,
            cooldown: cooldownSeconds.map {
                CooldownSummary(elapsed: .seconds($0), distanceMeters: cooldownDistanceMeters ?? 0,
                                strokes: cooldownStrokes ?? 0, calories: cooldownCalories ?? 0,
                                estimatedCalories: cooldownEstimatedCalories)
            },
            estimatedCalories: estimatedCalories,
            calorieSource: calorieSourceRaw.flatMap(CalorieSource.init(rawValue:)))
    }

    /// Copies all summary values including the cooldown scalars (not the samples or the status).
    func update(from summary: WorkoutSummary) {
        id = summary.id
        startDate = summary.startDate
        typeRaw = WorkoutType.of(summary.target).rawValue
        targetData = summary.target.flatMap { try? JSONEncoder().encode($0) }
        targetReached = summary.targetReached
        elapsedSeconds = Self.seconds(summary.elapsed)
        distanceMeters = summary.distanceMeters
        strokes = summary.strokes
        calories = summary.calories
        averagePaceSeconds = summary.averagePace.map(Self.seconds)
        averageSPM = summary.averageSPM
        maxSPM = summary.maxSPM
        averageHR = summary.averageHR
        maxHR = summary.maxHR
        cooldownSeconds = summary.cooldown.map { Self.seconds($0.elapsed) }
        cooldownDistanceMeters = summary.cooldown?.distanceMeters
        cooldownStrokes = summary.cooldown?.strokes
        cooldownCalories = summary.cooldown?.calories
        estimatedCalories = summary.estimatedCalories
        cooldownEstimatedCalories = summary.cooldown?.estimatedCalories
        calorieSourceRaw = summary.calorieSource?.rawValue
    }

    static func seconds(_ duration: Duration) -> Double {
        let c = duration.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}
