import Foundation
import Testing
import RowerKit
@testable import Rower

/// Text and choice rules of the cooldown screens and section (S09e T4, UC-16 AC1).
struct CooldownSectionRulesTests {
    @Test func levelText() {
        #expect(CooldownSectionRules.levelText(5...5) == "5")
        #expect(CooldownSectionRules.levelText(5...7) == "5–7")
        #expect(CooldownSectionRules.levelText(nil) == nil)
    }

    @Test func heartRateText() {
        #expect(CooldownSectionRules.heartRateText(start: 164, end: 118) == "164 → 118")
        #expect(CooldownSectionRules.heartRateText(start: nil, end: nil) == nil)
        #expect(CooldownSectionRules.heartRateText(start: 140, end: nil) == nil)
    }

    /// Time for distance, calorie and stroke targets and for workouts; distance for a time target.
    @Test func heroPerTarget() {
        #expect(CooldownSectionRules.hero(for: .distance(meters: 2_000)) == .time)
        #expect(CooldownSectionRules.hero(for: .calories(100)) == .time)
        #expect(CooldownSectionRules.hero(for: .strokes(500)) == .time)
        #expect(CooldownSectionRules.hero(for: .time(seconds: 600)) == .distance)
        #expect(CooldownSectionRules.hero(for: .intervals(IntervalWorkout.presets[0])) == .time)
        #expect(CooldownSectionRules.hero(for: nil) == .time)
    }

    @Test func heroValues() {
        let result = CooldownRulesTests.summary()
        #expect(CooldownSectionRules.heroValue(.time, result: result) == "8:00")
        #expect(CooldownSectionRules.heroValue(.distance, result: result) == LiveMetric.formatCount(2_000))
    }

    @Test func compactText() {
        #expect(CooldownSectionRules.compactText(hero: "7:52", distance: nil) == " · 7:52")
        #expect(CooldownSectionRules.compactText(hero: "1:23", distance: 240) == " · 1:23 · 240 m")
    }
}
