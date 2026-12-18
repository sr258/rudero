import Foundation

/// CSV export of a workout (UC-30 AC3). Pure function; columns are only ever appended.
public enum CSVExport {
    public static let header = "elapsed_s,distance_m,strokes,calories_kcal,spm,hr_bpm,hr_source,level,pace_s_per_500m,phase,spm_console,spm_count,cooldown,calories_est_kcal"

    /// `cooldownSamples` are the cooldown's own samples (t from 1); they follow the workout with
    /// continuing time and cumulative values and `cooldown` = 1 (UC-30 AC3).
    public static func data(summary: WorkoutSummary, samples: [WorkoutSample],
                            cooldownSamples: [WorkoutSample] = []) -> Data {
        var text = header + "\n"
        let hasEstimate = summary.estimatedCalories != nil
        let cooldown = CooldownTimeline.exported(summary: summary, workout: samples, cooldown: cooldownSamples)
        for (s, isCooldown) in samples.map({ ($0, false) }) + cooldown.map({ ($0, true) }) {
            let fields: [String] = [
                String(s.t), String(s.distance), String(s.strokes), String(s.calories),
                s.spm.map(String.init) ?? "",
                s.hr.map(String.init) ?? "",
                source(s.hrSource),
                s.level.map(String.init) ?? "",
                s.pace.map(pace) ?? "",
                s.phase.map(String.init) ?? "",
                s.spmConsole.map(String.init) ?? "",
                s.spmCount.map(String.init) ?? "",
                isCooldown ? "1" : "",
                hasEstimate ? s.caloriesEstimate.map(String.init) ?? "" : "",
            ]
            text += fields.joined(separator: ",") + "\n"
        }
        return Data(text.utf8)
    }

    private static func source(_ source: HeartRateSource?) -> String {
        switch source {
        case .strap: "strap"
        case .rower: "rower"
        case nil: ""
        }
    }

    /// One decimal, `.` separator regardless of the locale. Values that cannot be a pace
    /// (negative, non-finite, absurdly large) give an empty field instead of trapping in `Int(_:)`.
    private static func pace(_ seconds: Double) -> String {
        guard (0..<1e9).contains(seconds) else { return "" }
        let tenths = Int((seconds * 10).rounded())
        return "\(tenths / 10).\(tenths % 10)"
    }
}
