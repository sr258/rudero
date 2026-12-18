import Foundation
import Testing
import RowerKit
@testable import Rower

/// Presets and custom ranges of the target picker (UC-06 AC1).
struct TargetKindTests {
    @Test func customValuesAreClampedToTheRange() {
        #expect(TargetKind.distance.target(value: 0) == .distance(meters: 100))
        #expect(TargetKind.distance.target(value: 250_000) == .distance(meters: 100_000))
        #expect(TargetKind.calories.target(value: 0) == .calories(1))
        #expect(TargetKind.calories.target(value: 9_999) == .calories(5_000))
        #expect(TargetKind.strokes.target(value: 20_000) == .strokes(10_000))
        #expect(TargetKind.strokes.target(value: 42) == .strokes(42))
    }

    /// Time: minutes 1–180, seconds 0–55 in 5 s steps, so 1:00 to 180:55.
    @Test func timeRangeMatchesThePickers() {
        #expect(TargetKind.time.range == 60...(180 * 60 + 55))
        #expect(TargetKind.time.target(value: 20 * 60 + 5) == .time(seconds: 1_205))
    }

    @Test func presetsMatchTheirKind() {
        for kind in TargetKind.allCases {
            #expect(!kind.presets().isEmpty)
            #expect(kind.presets().allSatisfy { TargetKind.kind(of: $0) == kind && kind.range.contains(value($0)) })
        }
    }

    @Test func timePresetsAreFiveToSixtyMinutes() {
        #expect(TargetKind.time.presets() == [5, 10, 15, 20, 25, 30, 45, 60].map { .time(seconds: $0 * 60) })
    }

    @Test func demoAddsShortPresets() {
        #expect(TargetKind.time.presets(demo: true).first == .time(seconds: 60))
        #expect(TargetKind.distance.presets(demo: true).first == .distance(meters: 100))
        #expect(TargetKind.time.presets(demo: false).first == .time(seconds: 300))
        #expect(TargetKind.calories.presets(demo: true) == TargetKind.calories.presets())
        for kind in TargetKind.allCases {
            #expect(kind.presets(demo: true).allSatisfy { kind.range.contains(value($0)) })
        }
    }

    private func value(_ target: SessionTarget) -> Int {
        switch target {
        case .time(let seconds): seconds
        case .distance(let meters): meters
        case .calories(let kcal): kcal
        case .strokes(let count): count
        case .intervals, .program: 0
        }
    }
}

/// Opponent choice of the target picker (UC-14 AC3) and the start guards (Decision 21).
struct OpponentRulesTests {
    private func summary(target: SessionTarget?, reached: Bool = true) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: Date(timeIntervalSince1970: 1_700_000_000), target: target,
                       targetReached: reached, elapsed: .seconds(540), distanceMeters: 2_000, strokes: 250,
                       calories: 90, averagePace: .seconds(135), averageSPM: 24, maxSPM: 30,
                       averageHR: nil, maxHR: nil)
    }

    @Test func personalBestAndEarlierNeedAReference() {
        #expect(OpponentRules.available(references: []) == [.none, .fixedPace])
        #expect(OpponentRules.available(references: [summary(target: .calories(100))]) == [.none, .fixedPace])
        #expect(OpponentRules.available(references: [summary(target: .distance(meters: 2_000), reached: false)])
                == [.none, .fixedPace])
        #expect(OpponentRules.available(references: [summary(target: .distance(meters: 2_000))]) == Opponent.allCases)
    }

    @Test func opponentRestrictsKindsToTimeAndDistance() {
        #expect(OpponentRules.kinds(for: .none) == TargetKind.allCases)
        for opponent in [Opponent.personalBest, .earlierWorkout, .fixedPace] {
            #expect(OpponentRules.kinds(for: opponent) == [.time, .distance])
        }
    }

    @Test func recentsAreFilteredWithAnOpponent() {
        let recents: [SessionTarget] = [.calories(100), .distance(meters: 2_000), .strokes(100), .time(seconds: 600)]
        #expect(OpponentRules.recents(recents, for: .none) == recents)
        #expect(OpponentRules.recents(recents, for: .fixedPace) == [.distance(meters: 2_000), .time(seconds: 600)])
    }

    @Test func paceRangeAndRememberedValue() {
        #expect(OpponentRules.pace(stored: nil) == 150)
        #expect(OpponentRules.pace(stored: 135) == 135)
        #expect(OpponentRules.pace(stored: 10) == 60)
        #expect(OpponentRules.pace(stored: 999) == 300)
        #expect(OpponentRules.pace(minutes: 2, seconds: 15) == 135)
        #expect(OpponentRules.pace(minutes: 5, seconds: 30) == 300)
        #expect(OpponentRules.pace(minutes: 1, seconds: 0) == 60)
    }

    @Test func startGuards() {
        #expect(OpponentRules.shouldStart(sessionActive: false, connected: true, isDemo: true, wasDemo: true))
        #expect(!OpponentRules.shouldStart(sessionActive: true, connected: true, isDemo: true, wasDemo: true))
        #expect(!OpponentRules.shouldStart(sessionActive: false, connected: false, isDemo: true, wasDemo: true))
        #expect(!OpponentRules.shouldStart(sessionActive: false, connected: true, isDemo: false, wasDemo: true))
        #expect(!OpponentRules.shouldStart(sessionActive: false, connected: true, isDemo: true, wasDemo: false))
        #expect(OpponentRules.shouldStart(sessionActive: false, connected: true, isDemo: false, wasDemo: false))
    }

    @Test func leadText() {
        #expect(GhostLaneView.leadText(0) == "0")
        #expect(GhostLaneView.leadText(12) == "+12")
        #expect(GhostLaneView.leadText(-8) == "\u{2212}8")
    }
}

/// Layout rules of the flat target picker (UC-06 AC1/AC4, NFR-21).
struct TargetPickerLayoutTests {
    /// Two columns only for wide, short sheets (iPhone landscape), not for iPad, Mac or portrait.
    @Test func twoColumnsOnlyWhenWideAndShort() {
        #expect(TargetPickerLayout.twoColumns(width: 750, height: 330))
        #expect(TargetPickerLayout.twoColumns(width: 600, height: 499))
        #expect(!TargetPickerLayout.twoColumns(width: 402, height: 760))
        #expect(!TargetPickerLayout.twoColumns(width: 360, height: 420))
        #expect(!TargetPickerLayout.twoColumns(width: 600, height: 650))
    }

    /// Recents are their own row: any allowed kind, filtered by the opponent.
    @Test func recentItemsAreFilteredByOpponent() {
        let recents: [SessionTarget] = [.distance(meters: 2_000), .time(seconds: 1_200), .calories(100)]
        #expect(TargetPickerLayout.recentItems(recents: recents, opponent: .none) == recents)
        #expect(TargetPickerLayout.recentItems(recents: recents, opponent: .fixedPace) == Array(recents.prefix(2)))
        #expect(TargetPickerLayout.recentItems(recents: [], opponent: .none).isEmpty)
    }

    /// Presets are not mixed with recents; demo adds the short ones in front.
    @Test func presetItemsHoldOnlyPresets() {
        #expect(TargetPickerLayout.presetItems(kind: .strokes, isDemo: false) == TargetKind.strokes.presets())
        let demo = TargetPickerLayout.presetItems(kind: .time, isDemo: true)
        #expect(demo.first == .time(seconds: 60))
        #expect(Array(demo.dropFirst()) == [5, 10, 15, 20, 25, 30, 45, 60].map { .time(seconds: $0 * 60) })
    }

    /// Opponent names (I-13) and their catalog entries.
    @Test func opponentNamesAreInTheCatalog() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Rower/Resources/Localizable.xcstrings")
        let text = try String(contentsOf: url, encoding: .utf8)
        for key in ["Solo", "Steady pace", "Recent"] { #expect(text.contains("\"\(key)\" : {")) }
        // "None" is a key again since S11b (Settings overview: no rower or strap), not as an opponent.
        #expect(!text.contains("\"Fixed pace\" : {"))
    }
}
