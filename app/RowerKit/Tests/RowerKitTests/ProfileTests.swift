import Testing
@testable import RowerKit

struct ProfileTests {
    @Test func maxHRFromAge() {
        let p = Profile(birthYear: 1990)
        #expect(p.age(in: 2026) == 36)
        #expect(p.maxHR(in: 2026) == 183)
        #expect(p.zones(in: 2026)?.maxHR == 183)
    }

    @Test func tanakaFormula() {
        #expect(Profile(birthYear: 1981).maxHR(in: 2026) == 177) // age 45
        #expect(Profile(birthYear: 1966).maxHR(in: 2026) == 166) // age 60
    }

    @Test func overrideWins() {
        #expect(Profile(birthYear: 1990, maxHROverride: 195).maxHR(in: 2026) == 195)
        #expect(Profile(maxHROverride: 195).maxHR(in: 2026) == 195)
    }

    @Test func nothingWithoutData() {
        let p = Profile()
        #expect(p.age(in: 2026) == nil)
        #expect(p.maxHR(in: 2026) == nil)
        #expect(p.zones(in: 2026) == nil)
    }

    @Test func weightConversion() {
        #expect(Profile.pounds(fromKg: 80) == 176)
        #expect(abs(Profile.kg(fromPounds: 176) - 79.83) < 0.01)
    }

    @Test func poundRangeStaysInsideKgRange() {
        #expect(Profile.kg(fromPounds: Profile.weightRangeLb.lowerBound) >= 30)
        #expect(Profile.kg(fromPounds: Profile.weightRangeLb.upperBound) <= 250)
    }

    @Test func birthYearRangeFollowsCurrentYear() {
        #expect(Profile.birthYearRange(in: 2026) == 1926...2016)
    }

    @Test func ageNeverNegative() {
        let p = Profile(birthYear: 2030)
        #expect(p.age(in: 2026) == 0)
        #expect(p.maxHR(in: 2026) == 208)
    }
}
