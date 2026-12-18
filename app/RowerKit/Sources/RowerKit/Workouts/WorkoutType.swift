/// History filter and workout type (UC-17).
public enum WorkoutType: String, CaseIterable, Sendable {
    case all, justRow, distance, time, calories, strokes, intervals, program

    /// Type of a workout with the given target; `all` is never returned.
    public static func of(_ target: SessionTarget?) -> WorkoutType {
        switch target {
        case nil: .justRow
        case .distance: .distance
        case .time: .time
        case .calories: .calories
        case .strokes: .strokes
        case .intervals: .intervals
        case .program: .program
        }
    }
}
