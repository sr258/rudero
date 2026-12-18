import Testing
@testable import RowerKit

struct ReadingSmoothersTests {
    @Test func strokeRateMeanOfDurations() {
        var smoother = StrokeRateSmoother()
        #expect(smoother.value == nil)
        smoother.add(20, at: .seconds(0))
        #expect(smoother.value == 20)   // one reading: itself
        smoother.add(30, at: .seconds(2))
        #expect(smoother.value == 24)   // 60 / mean(3.0, 2.0), not the mean 25
    }

    @Test func strokeRateIgnoresZero() {
        var smoother = StrokeRateSmoother()
        smoother.add(0, at: .seconds(0))
        #expect(smoother.value == nil)
        smoother.add(24, at: .seconds(2))
        smoother.add(0, at: .seconds(4))
        #expect(smoother.value == 24)
    }

    @Test func strokeRateDropsReadingsOlderThanTwentySeconds() {
        var smoother = StrokeRateSmoother()
        smoother.add(30, at: .seconds(0))
        smoother.add(18, at: .seconds(20))   // exactly 20 s old: kept
        #expect(smoother.value == 22)        // 60 / mean(2.0, 3.333) = 22.5 -> 22
        smoother.add(18, at: .seconds(21))   // the first one is now older than 20 s
        #expect(smoother.value == 18)
    }

    @Test func strokeRateResets() {
        var smoother = StrokeRateSmoother()
        smoother.add(24, at: .seconds(0))
        smoother.reset()
        #expect(smoother.value == nil)
    }

    @Test func rowerHeartRateMeanOfThree() {
        var smoother = RowerHeartRateSmoother()
        #expect(smoother.value == nil)
        smoother.add(100, at: .seconds(1))
        smoother.add(103, at: .seconds(2))
        #expect(smoother.value == 102)   // 101.5 rounded
        smoother.add(106, at: .seconds(3))
        smoother.add(109, at: .seconds(4))
        #expect(smoother.value == 106)   // 103, 106, 109
        smoother.add(140, at: .seconds(20))   // older readings dropped
        #expect(smoother.value == 140)
        smoother.add(nil, at: .seconds(21))
        #expect(smoother.value == nil)
    }
}
