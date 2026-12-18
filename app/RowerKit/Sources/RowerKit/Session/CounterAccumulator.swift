/// Accumulates the console's counters (distance, calories, strokes) into totals that survive
/// counter resets (reconnect, console power cycle, BCD wrap-around at 9999).
///
/// Each counter is handled on its own: a value lower than the previous one of the same
/// counter is a reset, and the previous value is added to that counter's offset (UC-02 AC3).
public struct CounterAccumulator: Equatable, Sendable {
    private var distance = Counter()
    private var calorieCounter = Counter()
    private var strokeCounter = Counter()

    public init() {}

    /// Total distance in meters.
    public var distanceMeters: Int { distance.total }
    /// Total calories in kcal.
    public var calories: Int { calorieCounter.total }
    /// Total strokes.
    public var strokes: Int { strokeCounter.total }

    /// Adds the latest console values. `nil` values are ignored (the counter keeps its state).
    public mutating func add(distanceMeters: Int?, calories: Int?, strokeCount: Int?) {
        distance.add(distanceMeters)
        calorieCounter.add(calories)
        strokeCounter.add(strokeCount)
    }

    /// Clears all totals and remembered console values.
    public mutating func restart() {
        self = CounterAccumulator()
    }

    /// Sets all totals to 0 but keeps the last console values as the baseline, so the next
    /// reading only adds what the console counted since (a console still showing 500 m does
    /// not put 500 m back into the totals).
    public mutating func zeroTotals() {
        distance.zero()
        calorieCounter.zero()
        strokeCounter.zero()
    }

    private struct Counter: Equatable, Sendable {
        var offset = 0
        var last: Int?

        var total: Int { offset + (last ?? 0) }

        mutating func add(_ value: Int?) {
            guard let value else { return }
            if let last, value < last {
                offset += last
            }
            last = value
        }

        mutating func zero() {
            offset = -(last ?? 0)
        }
    }
}
