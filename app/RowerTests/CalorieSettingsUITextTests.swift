import Foundation
import Testing
import RowerKit
@testable import Rower

/// Footer texts for missing profile fields and the sex row layout rule (S09b T4b; UC-31 AC2).
struct CalorieSettingsUITextTests {
    @Test func footerNamesOnlyTheMissingFields() {
        func footer(_ p: Profile) -> String? { CalorieSettingRules.missingFieldsFooter(profile: p) }
        #expect(footer(Profile()) == "Needs year of birth, weight and sex in your profile.")
        #expect(footer(Profile(birthYear: 1980)) == "Needs weight and sex in your profile.")
        #expect(footer(Profile(birthYear: 1980, weightKg: 80)) == "Needs sex in your profile.")
        #expect(footer(Profile(weightKg: 80, sex: .female)) == "Needs year of birth in your profile.")
        #expect(footer(Profile(birthYear: 1980, sex: .male)) == "Needs weight in your profile.")
        #expect(footer(Profile(birthYear: 1980, weightKg: 80, sex: .male)) == nil)
    }

    @Test func sexRowIsInlineFrom500Points() {
        #expect(!CalorieSettingRules.sexRowIsInline(width: 288))
        #expect(!CalorieSettingRules.sexRowIsInline(width: 499.5))
        #expect(CalorieSettingRules.sexRowIsInline(width: 500))
        #expect(CalorieSettingRules.sexRowIsInline(width: 600))
    }
}
