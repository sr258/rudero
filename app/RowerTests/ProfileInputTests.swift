import RowerKit
import Testing
@testable import Rower

/// The numeric profile fields (S09 C11): what typed text means.
struct ProfileInputTests {
    @Test func emptyClearsTheValue() {
        #expect(ProfileInput.parse("", in: 30...250) == .empty)
        #expect(ProfileInput.parse("  ", in: 30...250) == .empty)
    }

    @Test func valuesInsideTheRangeAreValid() {
        #expect(ProfileInput.parse("30", in: Profile.weightRangeKg) == .valid(30))
        #expect(ProfileInput.parse("250", in: Profile.weightRangeKg) == .valid(250))
        #expect(ProfileInput.parse("1990", in: Profile.birthYearRange(in: 2026)) == .valid(1990))
    }

    @Test func valuesOutsideTheRangeOrNotNumbersAreInvalid() {
        #expect(ProfileInput.parse("29", in: Profile.weightRangeKg) == .invalid)
        #expect(ProfileInput.parse("251", in: Profile.weightRangeKg) == .invalid)
        #expect(ProfileInput.parse("1925", in: Profile.birthYearRange(in: 2026)) == .invalid)
        #expect(ProfileInput.parse("2017", in: Profile.birthYearRange(in: 2026)) == .invalid)
        #expect(ProfileInput.parse("19", in: Profile.birthYearRange(in: 2026)) == .invalid)
        #expect(ProfileInput.parse("7x", in: Profile.restingHRRange) == .invalid)
        #expect(ProfileInput.parse("-50", in: Profile.restingHRRange) == .invalid)
        #expect(ProfileInput.parse("٥٠", in: Profile.restingHRRange) == .invalid)
    }

    @Test func onlyEntriesThatCannotBecomeValidAreRed() {
        let years = Profile.birthYearRange(in: 2026)
        #expect(!ProfileInput.showsError("19", in: years))
        #expect(!ProfileInput.showsError("199", in: years))
        #expect(!ProfileInput.showsError("1990", in: years))
        #expect(!ProfileInput.showsError("", in: years))
        #expect(ProfileInput.showsError("1900", in: years))
        #expect(ProfileInput.showsError("20260", in: years))
        #expect(!ProfileInput.showsError("2", in: Profile.weightRangeKg))
        #expect(ProfileInput.showsError("300", in: Profile.weightRangeKg))
        #expect(ProfileInput.showsError("7x", in: Profile.restingHRRange))
        #expect(ProfileInput.showsError("-5", in: Profile.restingHRRange))
    }

    @Test func promptShowsTheRange() {
        #expect(ProfileInput.rangePrompt(30...120) == "30–120")
    }
}
