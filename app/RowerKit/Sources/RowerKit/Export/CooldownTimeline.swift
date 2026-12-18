/// The cooldown samples as a continuation of the workout samples (UC-30 AC3): the same
/// timeline for CSV, TCX, FIT and Health, so distances and records never drop back to 0.
public enum CooldownTimeline {
    /// The cooldown samples of an export, continued after the workout; empty without a cooldown.
    public static func exported(summary: WorkoutSummary, workout: [WorkoutSample],
                                cooldown: [WorkoutSample]) -> [WorkoutSample] {
        summary.cooldown == nil ? [] : continued(workout: workout, cooldown: cooldown)
    }

    /// The cooldown samples with `t` offset by the last workout second, and cumulative
    /// distance, strokes and calories continuing from the workout's last sample.
    public static func continued(workout: [WorkoutSample], cooldown: [WorkoutSample]) -> [WorkoutSample] {
        let last = workout.last
        return cooldown.map { sample in
            var next = sample
            next.t += last?.t ?? 0
            next.distance += last?.distance ?? 0
            next.strokes += last?.strokes ?? 0
            next.calories += last?.calories ?? 0
            next.caloriesEstimate = sample.caloriesEstimate.map { $0 + (last?.caloriesEstimate ?? 0) }
            next.phase = nil
            return next
        }
    }
}
