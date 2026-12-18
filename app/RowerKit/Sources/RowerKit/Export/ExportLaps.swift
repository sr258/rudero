import Foundation

/// One lap of an exported workout (UC-30 AC4): an interval phase, or the whole workout.
public struct ExportLap: Equatable, Sendable {
    public var startOffset: Int
    public var seconds: Int
    public var meters: Int
    public var calories: Int
    public var strokes: Int
    public var averageHR: Int?
    public var maxHR: Int?
    public var averageSPM: Int?
    public var maxSPM: Int?
    public var isRest: Bool
    /// The cooldown after the workout (UC-08 AC8): TCX resting, FIT intensity cooldown.
    public var isCooldown = false
    public var samples: [WorkoutSample]
}

/// Splits a workout into laps; shared by the TCX and FIT encoders.
public enum ExportLaps {
    /// `cooldownSamples` are the cooldown's own samples; with `summary.cooldown` they add a last lap
    /// that continues the timeline of the workout (`CooldownTimeline`).
    public static func make(summary: WorkoutSummary, samples: [WorkoutSample],
                            cooldownSamples: [WorkoutSample] = [],
                            source: CalorieSource = .console) -> [ExportLap] {
        var laps = workoutLaps(summary: summary, samples: samples, source: source)
        if let cooldown = summary.cooldown {
            let continued = CooldownTimeline.continued(workout: samples, cooldown: cooldownSamples)
            let end = laps.last.map { $0.startOffset + $0.seconds } ?? 0
            let spms = activeSPM(continued)
            let hrs = continued.compactMap(\.hr)
            laps.append(ExportLap(
                startOffset: end, seconds: Int(cooldown.elapsed.components.seconds),
                meters: cooldown.distanceMeters,
                calories: CalorieDisplay.value(console: cooldown.calories, estimate: cooldown.estimatedCalories,
                                               source: source).kcal, strokes: cooldown.strokes,
                averageHR: mean(hrs), maxHR: hrs.max(), averageSPM: mean(spms), maxSPM: spms.max(),
                isRest: false, isCooldown: true, samples: continued))
        }
        return laps
    }

    private static func workoutLaps(summary: WorkoutSummary, samples: [WorkoutSample],
                                    source: CalorieSource) -> [ExportLap] {
        guard !samples.isEmpty else {
            let seconds = Int(summary.elapsed.components.seconds)
            return [ExportLap(startOffset: 0, seconds: seconds, meters: summary.distanceMeters,
                              calories: CalorieDisplay.workout(summary, source: source).kcal, strokes: summary.strokes,
                              averageHR: summary.averageHR, maxHR: summary.maxHR,
                              averageSPM: summary.averageSPM, maxSPM: summary.maxSPM,
                              isRest: false, samples: [])]
        }
        // Runs of equal phase; nil samples join the current run, leading nils the first run with a phase.
        var runs: [(phase: Int?, samples: [WorkoutSample])] = []
        var pendingNil: [WorkoutSample] = []
        for s in samples {
            if let p = s.phase {
                if let last = runs.last, last.phase == p {
                    runs[runs.count - 1].samples.append(s)
                } else {
                    runs.append((p, pendingNil + [s]))
                    pendingNil = []
                }
            } else if runs.isEmpty {
                pendingNil.append(s)
            } else {
                runs[runs.count - 1].samples.append(s)
            }
        }
        if runs.isEmpty { runs = [(nil, pendingNil)] }

        // One series for the whole part: the estimate when chosen and stored, else the console value;
        // a sample without `ce` carries the previous value.
        let useEstimate = CalorieDisplay.workout(summary, source: source).isEstimate
        var carried = 0
        let kcal: [Int] = samples.map { s in
            guard useEstimate else { return s.calories }
            carried = s.caloriesEstimate ?? carried
            return carried
        }
        var offsets: [Int] = []
        var index = 0
        for run in runs {
            index += run.samples.count
            offsets.append(kcal[index - 1])
        }
        var laps: [ExportLap] = []
        var previous: WorkoutSample?
        var runIndex = 0
        for run in runs {
            let last = run.samples[run.samples.count - 1]
            let spms = activeSPM(run.samples)
            let hrs = run.samples.compactMap(\.hr)
            laps.append(ExportLap(
                startOffset: previous?.t ?? 0, seconds: last.t - (previous?.t ?? 0),
                meters: last.distance - (previous?.distance ?? 0),
                calories: offsets[runIndex] - (runIndex > 0 ? offsets[runIndex - 1] : 0),
                strokes: last.strokes - (previous?.strokes ?? 0),
                averageHR: mean(hrs), maxHR: hrs.max(), averageSPM: mean(spms), maxSPM: spms.max(),
                isRest: (run.phase ?? 0) % 2 == 1, samples: run.samples))
            previous = last
            runIndex += 1
        }
        return laps
    }
}
