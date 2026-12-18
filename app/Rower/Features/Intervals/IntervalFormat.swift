import RowerKit
import SwiftUI

/// Text for interval workouts and programs (S06 Decision 19). Views get `Text` values built from
/// format keys, so the language of the environment applies (ADR 0004).
enum IntervalFormat {
    static let nameLimit = 40

    /// m:ss, or h:mm:ss from one hour on.
    static func time(seconds: Int) -> String { LiveMetric.formatTime(.seconds(seconds)) }

    static func length(_ length: PhaseLength) -> Text {
        switch length {
        case .time(let seconds): Text(verbatim: time(seconds: seconds))
        case .distance(let meters): Text("\(LiveMetric.formatCount(meters)) m")
        }
    }

    /// "8 × 1:00 / 1:00" (work / rest).
    static func structure(_ workout: IntervalWorkout) -> Text {
        Text("\(workout.repetitions) × \(length(workout.work.length)) / \(length(workout.rest.length))")
    }

    /// The name, or the structure when no name is set.
    static func displayName(_ workout: IntervalWorkout) -> Text {
        workout.name.isEmpty ? structure(workout) : Text(verbatim: workout.name)
    }

    /// Workout type label (summary, history, live title): "Name · structure" or the structure.
    static func label(_ workout: IntervalWorkout) -> Text {
        workout.name.isEmpty ? structure(workout) : Text("\(Text(verbatim: workout.name)) · \(structure(workout))")
    }

    /// Type of a stored workout (history row, detail title): the plan label for intervals and
    /// programs, else the type name.
    static func typeLabel(_ target: SessionTarget?) -> Text {
        switch target {
        case .intervals(let workout): label(workout)
        case .program(let run): label(run)
        default: Text(WorkoutType.of(target).title)
        }
    }

    /// "Rising tide · 15 min".
    static func label(_ run: ProgramRun) -> Text {
        guard let program = ResistanceProgram.classic.first(where: { $0.id == run.programID }) else {
            return Text("Program")
        }
        return Text("\(Text(ProgramName.key(for: program))) · \(run.minutes) min")
    }

    /// "Levels 10 / 4" when a level is set on work or rest.
    static func levelHint(_ workout: IntervalWorkout) -> Text? {
        levelHintString(workout).map { Text(verbatim: $0) }
    }

    /// `levelHint` as a plain string ("–" for a phase without level).
    static func levelHintString(_ workout: IntervalWorkout) -> String? {
        let work = workout.work.level, rest = workout.rest.level
        guard work != nil || rest != nil else { return nil }
        let workText = work.map(String.init) ?? "–", restText = rest.map(String.init) ?? "–"
        return String(localized: "Levels \(workText) / \(restText)")
    }

    /// Name of a copy: "%@ copy" of the display name, at most 40 characters (Decision 20).
    static func copyName(of workout: IntervalWorkout) -> String {
        let base = displayString(workout)
        return String(String(localized: "\(base) copy").prefix(nameLimit))
    }

    /// `displayName` as a plain string (alert titles, copy names).
    static func displayString(_ workout: IntervalWorkout) -> String {
        workout.name.isEmpty ? structureString(workout) : workout.name
    }

    private static func structureString(_ workout: IntervalWorkout) -> String {
        func part(_ length: PhaseLength) -> String {
            switch length {
            case .time(let seconds): time(seconds: seconds)
            case .distance(let meters): LiveMetric.formatCount(meters) + " m"
            }
        }
        return "\(workout.repetitions) × \(part(workout.work.length)) / \(part(workout.rest.length))"
    }

    /// Footer of the editor (Decision 18): total time or distance.
    static func total(_ workout: IntervalWorkout) -> Text {
        let n = workout.repetitions
        switch (workout.work.length, workout.rest.length) {
        case (.time(let work), .time(let rest)):
            return Text("Total about \(time(seconds: n * work + (n - 1) * rest))")
        case (.distance(let meters), _):
            return Text("Total \(LiveMetric.formatCount(n * meters)) m work")
        case (.time(let work), .distance):
            return Text("Total \(time(seconds: n * work)) work")
        }
    }
}
