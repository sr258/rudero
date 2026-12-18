/// Target of a session (UC-06): time, distance, calories or strokes; or an interval
/// workout (UC-10) or a resistance program (UC-11).
public enum SessionTarget: Codable, Hashable, Sendable {
    case time(seconds: Int)
    case distance(meters: Int)
    case calories(Int)
    case strokes(Int)
    case intervals(IntervalWorkout)
    case program(ProgramRun)
}
