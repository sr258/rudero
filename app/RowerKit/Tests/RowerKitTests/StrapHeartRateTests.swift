import Testing
@testable import RowerKit

struct StrapHeartRateTests {
    @Test func staleAfterFiveSeconds() {
        var hr = StrapHeartRate()
        #expect(hr.value(at: .seconds(1)) == nil)
        hr.received(80, at: .seconds(10))
        #expect(hr.value(at: .milliseconds(14_900)) == 80)
        #expect(hr.value(at: .seconds(15)) == nil)
    }

    @Test func nilClears() {
        var hr = StrapHeartRate()
        hr.received(80, at: .seconds(10))
        hr.received(nil, at: .seconds(11))
        #expect(hr.value(at: .seconds(12)) == nil)
    }
}
