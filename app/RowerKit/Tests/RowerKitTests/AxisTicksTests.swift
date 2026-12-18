import Testing
@testable import RowerKit

struct AxisTicksTests {
    @Test func expectedValues() {
        #expect(AxisTicks.values(lower: 150, upper: 170) == [150, 160, 170])
        #expect(AxisTicks.values(lower: 156.2, upper: 156.8) == [156, 157])
        #expect(AxisTicks.values(lower: 156.2, upper: 157.4) == [156, 158])
        #expect(AxisTicks.values(lower: 120, upper: 180) == [120, 140, 160, 180])
        #expect(AxisTicks.values(lower: 1, upper: 24) == [5, 10, 15, 20])
        #expect(AxisTicks.values(lower: 140, upper: 140) == [140, 141])
        // Step 2 gives five ticks, step 5 only one: the end points instead of a single label.
        #expect(AxisTicks.values(lower: 16, upper: 24) == [16, 24])
        #expect(AxisTicks.values(lower: 24, upper: 16) == [16, 24])
    }

    @Test func ticksAreDistinctWholeNumbers() {
        for lo in stride(from: 100.0, to: 200, by: 7.3) {
            for span in [0.0, 0.3, 1.1, 4, 25, 90] {
                let ticks = AxisTicks.values(lower: lo, upper: lo + span)
                #expect(ticks.count >= 2)
                #expect(Set(ticks.map { Int($0.rounded()) }).count == ticks.count)
            }
        }
    }
}
