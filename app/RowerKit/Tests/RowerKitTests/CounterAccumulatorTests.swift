import Testing
@testable import RowerKit

struct CounterAccumulatorTests {
    @Test func startsAtZero() {
        let acc = CounterAccumulator()
        #expect(acc.distanceMeters == 0 && acc.calories == 0 && acc.strokes == 0)
    }

    @Test func followsIncreasingCounters() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 10, calories: 1, strokeCount: 2)
        acc.add(distanceMeters: 50, calories: 3, strokeCount: 8)
        #expect(acc.distanceMeters == 50)
        #expect(acc.calories == 3)
        #expect(acc.strokes == 8)
    }

    @Test func resetIsHandledPerCounter() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 500, calories: 20, strokeCount: 40)
        // Only distance resets.
        acc.add(distanceMeters: 30, calories: 21, strokeCount: 41)
        #expect(acc.distanceMeters == 530)
        #expect(acc.calories == 21)
        #expect(acc.strokes == 41)
        // Now all reset (console power cycle).
        acc.add(distanceMeters: 0, calories: 0, strokeCount: 0)
        acc.add(distanceMeters: 20, calories: 1, strokeCount: 2)
        #expect(acc.distanceMeters == 550)
        #expect(acc.calories == 22)
        #expect(acc.strokes == 43)
    }

    @Test func bcdWrapAround() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: nil, calories: 9998, strokeCount: nil)
        acc.add(distanceMeters: nil, calories: 9999, strokeCount: nil)
        acc.add(distanceMeters: nil, calories: 0, strokeCount: nil)
        acc.add(distanceMeters: nil, calories: 2, strokeCount: nil)
        #expect(acc.calories == 10001)
    }

    @Test func nilIsIgnored() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 100, calories: 5, strokeCount: 10)
        acc.add(distanceMeters: nil, calories: nil, strokeCount: nil)
        #expect(acc.distanceMeters == 100 && acc.calories == 5 && acc.strokes == 10)
        // A nil in between is not a reset.
        acc.add(distanceMeters: 110, calories: 6, strokeCount: 11)
        #expect(acc.distanceMeters == 110 && acc.calories == 6 && acc.strokes == 11)
    }

    @Test func equalValueIsNoReset() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 100, calories: 5, strokeCount: 10)
        acc.add(distanceMeters: 100, calories: 5, strokeCount: 10)
        #expect(acc.distanceMeters == 100 && acc.calories == 5 && acc.strokes == 10)
    }

    @Test func restartClearsEverything() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 500, calories: 20, strokeCount: 40)
        acc.add(distanceMeters: 10, calories: 1, strokeCount: 1)
        acc.restart()
        #expect(acc == CounterAccumulator())
        // After restart a lower value is not treated as a reset.
        acc.add(distanceMeters: 5, calories: 1, strokeCount: 1)
        #expect(acc.distanceMeters == 5)
    }

    @Test func zeroTotalsKeepsBaseline() {
        var acc = CounterAccumulator()
        acc.add(distanceMeters: 500, calories: 20, strokeCount: 40)
        acc.zeroTotals()
        #expect(acc.distanceMeters == 0 && acc.calories == 0 && acc.strokes == 0)
        acc.add(distanceMeters: 530, calories: 20, strokeCount: 43)
        #expect(acc.distanceMeters == 30 && acc.calories == 0 && acc.strokes == 3)
        acc.add(distanceMeters: 10, calories: 1, strokeCount: 1)
        #expect(acc.distanceMeters == 40 && acc.calories == 1 && acc.strokes == 4)
    }

    @Test func zeroTotalsBeforeAnyValue() {
        var acc = CounterAccumulator()
        acc.zeroTotals()
        acc.add(distanceMeters: 10, calories: nil, strokeCount: nil)
        #expect(acc.distanceMeters == 10)
    }
}
