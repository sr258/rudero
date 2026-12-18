import Testing
@testable import RowerKit

struct HeartRateSelectionTests {
    @Test func table() {
        let values: [Int?] = [nil, 0, 100]
        for strap in values {
            for rower in values {
                let result = HeartRateSelection.select(strap: strap, rower: rower)
                if strap == 100 {
                    #expect(result?.bpm == 100 && result?.source == .strap)
                } else if rower == 100 {
                    #expect(result?.bpm == 100 && result?.source == .rower)
                } else {
                    #expect(result == nil)
                }
            }
        }
        let both = HeartRateSelection.select(strap: 90, rower: 120)
        #expect(both?.bpm == 90 && both?.source == .strap)
    }
}
