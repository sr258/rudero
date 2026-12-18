import Foundation
import Testing
import RowerKit
@testable import Rower

/// "Choose, then Start" rules of the target picker (UC-06 AC1/AC4, NFR-22).
struct TargetPickerRulesTests {
    private let recents: [SessionTarget] = [.calories(100), .distance(meters: 2_000), .time(seconds: 1_200)]
    private let english = Locale(identifier: "en_US")

    // MARK: Initial selection

    @Test func newestValidRecentIsSelected() {
        #expect(TargetPickerRules.initialSelection(recents: recents, opponent: .none) == .tile(.calories(100)))
        // Steady pace allows only time and distance: the newest of those.
        #expect(TargetPickerRules.initialSelection(recents: recents, opponent: .fixedPace) == .tile(.distance(meters: 2_000)))
    }

    @Test func noRecentMeansNoSelection() {
        #expect(TargetPickerRules.initialSelection(recents: [], opponent: .none) == nil)
        #expect(TargetPickerRules.initialSelection(recents: [.calories(100), .strokes(500)], opponent: .fixedPace) == nil)
    }

    // MARK: Opponent change

    @Test func opponentChangeClearsATileItDoesNotAllow() {
        #expect(TargetPickerRules.selectionAfter(.tile(.calories(100)), opponent: .fixedPace, kind: .distance) == nil)
        #expect(TargetPickerRules.selectionAfter(.tile(.strokes(500)), opponent: .personalBest, kind: .distance) == nil)
        #expect(TargetPickerRules.selectionAfter(.tile(.distance(meters: 2_000)), opponent: .fixedPace, kind: .calories)
                == .tile(.distance(meters: 2_000)))
        #expect(TargetPickerRules.selectionAfter(.tile(.calories(100)), opponent: .none, kind: .calories) == .tile(.calories(100)))
    }

    @Test func opponentChangeClearsTheCustomValueOfAKindItDoesNotAllow() {
        #expect(TargetPickerRules.selectionAfter(.custom, opponent: .fixedPace, kind: .calories) == nil)
        #expect(TargetPickerRules.selectionAfter(.custom, opponent: .fixedPace, kind: .time) == .custom)
        #expect(TargetPickerRules.selectionAfter(.custom, opponent: .none, kind: .strokes) == .custom)
        #expect(TargetPickerRules.selectionAfter(nil, opponent: .none, kind: .distance) == nil)
    }

    // MARK: Tile and custom value

    @Test func tappingATileSelectsItAndClearsTheCustomText() {
        let tapped = TargetPickerRules.tap(.distance(meters: 1_500))
        #expect(tapped.selection == .tile(.distance(meters: 1_500)))
        #expect(tapped.customText.isEmpty)
    }

    @Test func focusingOrTypingTheCustomValueSelectsIt() {
        let tile = PickerSelection.tile(.distance(meters: 2_000))
        #expect(TargetPickerRules.selectionAfterCustomEdit(tile, text: "", focused: true) == .custom)
        #expect(TargetPickerRules.selectionAfterCustomEdit(tile, text: "17", focused: false) == .custom)
        #expect(TargetPickerRules.selectionAfterCustomEdit(nil, text: "1750", focused: true) == .custom)
        // The text cleared by a tile tap or a kind switch leaves the selection alone.
        #expect(TargetPickerRules.selectionAfterCustomEdit(tile, text: "", focused: false) == tile)
        #expect(TargetPickerRules.selectionAfterCustomEdit(nil, text: "", focused: false) == nil)
    }

    /// Switching the kind clears only the typed text (the view's rule), never the selection: a tile
    /// still starts, a custom selection yields no target until a value is typed.
    @Test func kindSwitchKeepsTheSelection() {
        let tile = PickerSelection.tile(.distance(meters: 2_000))
        #expect(TargetPickerRules.startTarget(selection: tile, kind: .calories, customText: "", minutes: 20, seconds: 0)
                == .distance(meters: 2_000))
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .calories, customText: "", minutes: 20, seconds: 0) == nil)
    }

    // MARK: Start target

    @Test func startTargetOfATile() {
        #expect(TargetPickerRules.startTarget(selection: .tile(.strokes(1_200)), kind: .distance, customText: "99",
                                              minutes: 1, seconds: 0) == .strokes(1_200))
        #expect(TargetPickerRules.startTarget(selection: nil, kind: .distance, customText: "1750", minutes: 20, seconds: 0) == nil)
    }

    @Test func startTargetOfACustomValue() {
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .distance, customText: "1750", minutes: 20, seconds: 0)
                == .distance(meters: 1_750))
        // Grouping separators are ignored.
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .distance, customText: "1,750", minutes: 20, seconds: 0)
                == .distance(meters: 1_750))
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .calories, customText: "42", minutes: 20, seconds: 0)
                == .calories(42))
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .strokes, customText: "10000", minutes: 20, seconds: 0)
                == .strokes(10_000))
    }

    @Test func emptyOrInvalidCustomValueStartsNothing() {
        for text in ["", "abc", "99", "100001"] {
            #expect(TargetPickerRules.startTarget(selection: .custom, kind: .distance, customText: text, minutes: 20, seconds: 0) == nil)
        }
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .calories, customText: "0", minutes: 20, seconds: 0) == nil)
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .strokes, customText: "10001", minutes: 20, seconds: 0) == nil)
    }

    @Test func startTargetOfTheTimeMenus() {
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .time, customText: "", minutes: 20, seconds: 5)
                == .time(seconds: 1_205))
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .time, customText: "", minutes: 180, seconds: 55)
                == .time(seconds: 180 * 60 + 55))
        #expect(TargetPickerRules.startTarget(selection: .custom, kind: .time, customText: "", minutes: 1, seconds: 0)
                == .time(seconds: 60))
    }

    // MARK: Summary

    @Test func summaryNamesWhatStarts() {
        #expect(TargetPickerRules.summary(target: .distance(meters: 2_000), choice: nil, locale: english) == "2,000 m · Solo")
        #expect(TargetPickerRules.summary(target: .distance(meters: 2_500), choice: .fixedPace(150), locale: english)
                == "2,500 m · vs. 2:30 /500 m")
        #expect(TargetPickerRules.summary(target: .time(seconds: 1_200), choice: nil, locale: english) == "20:00 min · Solo")
        #expect(TargetPickerRules.summary(target: .calories(150), choice: nil, locale: english) == "150 kcal · Solo")
        #expect(TargetPickerRules.summary(target: .strokes(1_200), choice: nil, locale: english) == "1,200 strokes · Solo")
    }

    @Test func summaryWithoutATarget() {
        #expect(TargetPickerRules.summary(target: nil, choice: nil, locale: english) == "Choose a target")
        #expect(TargetPickerRules.summary(target: nil, choice: .fixedPace(150), locale: english) == "Choose a target")
    }

    // MARK: Tiles

    @Test func tileShowsNumberAndUnit() {
        #expect(TargetTile.parts(.distance(meters: 10_000), locale: english).number == "10,000")
        #expect(TargetTile.parts(.strokes(1_200), locale: english).number == "1,200")
        #expect(TargetTile.parts(.time(seconds: 1_200), locale: english).number == "20:00")
        #expect(TargetTile.parts(.time(seconds: 3_600), locale: english).number == "60:00")
        #expect(TargetTile.parts(.time(seconds: 65), locale: english).number == "1:05")
        #expect(TargetTile.text(.distance(meters: 500), locale: english) == "500 m")
    }

    // MARK: Presets (UC-06 AC1)

    @Test func presetLists() {
        #expect(TargetKind.time.presets() == [5, 10, 15, 20, 25, 30, 45, 60].map { .time(seconds: $0 * 60) })
        #expect(TargetKind.distance.presets()
                == [500, 1_000, 1_500, 2_000, 2_500, 3_000, 4_000, 5_000, 6_000, 10_000].map { .distance(meters: $0) })
        #expect(TargetKind.calories.presets() == [25, 50, 75, 100, 150, 200, 250, 300].map { .calories($0) })
        #expect(TargetKind.strokes.presets() == [100, 200, 300, 400, 500, 600, 800, 1_000, 1_200, 2_000].map { .strokes($0) })
        #expect(TargetKind.distance.presets(demo: true) == [.distance(meters: 100)] + TargetKind.distance.presets())
        #expect(TargetKind.time.presets(demo: true) == [.time(seconds: 60)] + TargetKind.time.presets())
    }

    // MARK: Columns

    @Test func columnsPerWidthAndTextSize() {
        #expect(TargetPickerLayout.columns(width: 320, twoColumns: false, accessibilitySize: false) == 3)
        #expect(TargetPickerLayout.columns(width: 402, twoColumns: false, accessibilitySize: false) == 3)
        #expect(TargetPickerLayout.columns(width: 390, twoColumns: false, accessibilitySize: false) == 3)
        // Largest iPhone portrait.
        #expect(TargetPickerLayout.columns(width: 440, twoColumns: false, accessibilitySize: false) == 3)
        #expect(TargetPickerLayout.columns(width: 519, twoColumns: false, accessibilitySize: false) == 3)
        #expect(TargetPickerLayout.columns(width: 520, twoColumns: false, accessibilitySize: false) == 5)
        // iPad form sheets (iOS 17 540 pt, iPad Pro 11 landscape ≈ 580 pt).
        #expect(TargetPickerLayout.columns(width: 540, twoColumns: false, accessibilitySize: false) == 5)
        #expect(TargetPickerLayout.columns(width: 580, twoColumns: false, accessibilitySize: false) == 5)
        #expect(TargetPickerLayout.columns(width: 600, twoColumns: false, accessibilitySize: false) == 5)
        #expect(TargetPickerLayout.columns(width: 580, twoColumns: false, accessibilitySize: true) == 1)
        #expect(TargetPickerLayout.columns(width: 1_024, twoColumns: false, accessibilitySize: false) == 5)
        #expect(TargetPickerLayout.columns(width: 874, twoColumns: true, accessibilitySize: false) == 4)
        #expect(TargetPickerLayout.columns(width: 402, twoColumns: false, accessibilitySize: true) == 1)
        #expect(TargetPickerLayout.columns(width: 1_024, twoColumns: false, accessibilitySize: true) == 1)
        #expect(TargetPickerLayout.columns(width: 874, twoColumns: true, accessibilitySize: true) == 1)
    }

    // MARK: Layout freeze (I-23) and Remove from Recent (I-22)

    @Test func layoutDecisionIsFrozenWhileTheCustomFieldHasFocus() {
        // First decision: always the proposed one, even when focused.
        #expect(TargetPickerLayout.decision(previous: nil, proposed: true, customFocused: false))
        #expect(TargetPickerLayout.decision(previous: nil, proposed: true, customFocused: true))
        // Focused keeps the previous decision (the keyboard shrank the sheet).
        #expect(!TargetPickerLayout.decision(previous: false, proposed: true, customFocused: true))
        #expect(TargetPickerLayout.decision(previous: true, proposed: false, customFocused: true))
        // Unfocused takes the proposed one.
        #expect(TargetPickerLayout.decision(previous: false, proposed: true, customFocused: false))
        #expect(!TargetPickerLayout.decision(previous: true, proposed: false, customFocused: false))
    }

    @Test func typeControlIsAMenuAtAccessibilitySizes() {
        #expect(TargetPickerLayout.typeControlAsMenu(accessibilitySize: true))
        #expect(!TargetPickerLayout.typeControlAsMenu(accessibilitySize: false))
    }

    @Test func removingTheSelectedTileClearsTheSelection() {
        let tile = SessionTarget.distance(meters: 2_000)
        #expect(TargetPickerRules.selectionAfter(removing: tile, from: .tile(tile)) == nil)
        #expect(TargetPickerRules.selectionAfter(removing: tile, from: .tile(.calories(100))) == .tile(.calories(100)))
        #expect(TargetPickerRules.selectionAfter(removing: tile, from: .custom) == .custom)
        #expect(TargetPickerRules.selectionAfter(removing: tile, from: nil) == nil)
    }

    // MARK: Personal best and Earlier workout (I-29)

    private let summaries = Fixtures.statisticsSummaries()
    private let levels = Fixtures.statisticsLevels()
    private let utc = TimeZone(identifier: "UTC")!
    private let british = Locale(identifier: "en_GB")

    private func best(_ target: SessionTarget, level: Int) -> WorkoutSummary {
        GhostReferences.bests(in: summaries, levels: levels).first { $0.key == BestKey(target: target, level: level) }!.best
    }

    @Test func bestsAreGroupedByTargetType() {
        let bests = GhostReferences.bests(in: GhostReferences.candidates(summaries), levels: levels)
        let sections = TargetPickerRules.sections(of: bests)
        #expect(sections.map(\.kind) == [.distance, .time])
        #expect(sections[0].entries.allSatisfy { TargetKind.kind(of: $0.key.target) == .distance })
        #expect(sections[1].entries.allSatisfy { TargetKind.kind(of: $0.key.target) == .time })
        #expect(sections.reduce(0) { $0 + $1.entries.count } == bests.count)
        // Only non-empty sections.
        let distanceOnly = bests.filter { TargetKind.kind(of: $0.key.target) == .distance }
        #expect(TargetPickerRules.sections(of: distanceOnly).map(\.kind) == [.distance])
        #expect(TargetPickerRules.sections(of: []).isEmpty)
    }

    @Test func referenceSelectionResolvesAndStarts() {
        let candidates = GhostReferences.candidates(summaries)
        let chosen = best(.distance(meters: 2_000), level: 10)
        let selection = PickerSelection.reference(chosen.id)
        #expect(TargetPickerRules.reference(for: selection, in: candidates)?.id == chosen.id)
        #expect(TargetPickerRules.target(of: chosen) == .distance(meters: 2_000))
        // Start is disabled without a selection, and a tile or custom selection names no reference.
        #expect(TargetPickerRules.reference(for: nil, in: candidates) == nil)
        #expect(TargetPickerRules.reference(for: .custom, in: candidates) == nil)
        #expect(TargetPickerRules.reference(for: .reference(UUID()), in: candidates) == nil)
        // The reference selection never starts through the tile path.
        #expect(TargetPickerRules.startTarget(selection: selection, kind: .distance, customText: "", minutes: 20, seconds: 0) == nil)
    }

    @Test func opponentChangeClearsAReference() {
        let selection = PickerSelection.reference(UUID())
        for opponent in Opponent.allCases {
            #expect(TargetPickerRules.selectionAfter(selection, opponent: opponent, kind: .distance) == nil)
        }
    }

    @Test func tileSecondLineWithAndWithoutLevel() {
        #expect(TargetPickerRules.tileSecondLine(.distance(meters: 2_000), level: 10, locale: english) == "m · Level 10")
        #expect(TargetPickerRules.tileSecondLine(.time(seconds: 600), level: 10, locale: english) == "min · Level 10")
        #expect(TargetPickerRules.tileSecondLine(.distance(meters: 2_000), level: nil, locale: english) == "m")
        #expect(TargetPickerRules.tileSecondLine(.time(seconds: 600), level: nil, locale: english) == "min")
    }

    @Test func resultOfADistanceBestIsTheTimeOfATimeBestTheMeters() {
        #expect(TargetPickerRules.resultText(best(.distance(meters: 2_000), level: 10), locale: english) == "8:25")
        #expect(TargetPickerRules.resultText(best(.time(seconds: 1_800), level: 10), locale: english) == "7,512 m")
    }

    @Test func personalBestSummaryText() {
        let chosen = best(.distance(meters: 2_000), level: 10)
        #expect(TargetPickerRules.referenceSummary(opponent: .personalBest, reference: chosen, level: 10, locale: english)
                == "2,000 m · Level 10 · vs. 8:25")
        #expect(TargetPickerRules.referenceSummary(opponent: .personalBest, reference: chosen, level: nil, locale: english)
                == "2,000 m · vs. 8:25")
        #expect(TargetPickerRules.referenceSummary(opponent: .personalBest, reference: nil, level: nil, locale: english)
                == "Choose a personal best")
    }

    @Test func earlierWorkoutSummaryAndRowTexts() {
        let workout = best(.distance(meters: 2_000), level: 10)
        let date = TargetPickerRules.dateText(workout.startDate, locale: british, timeZone: utc)
        #expect(TargetPickerRules.referenceSummary(opponent: .earlierWorkout, reference: workout, level: 10, locale: british,
                                                   timeZone: utc) == "2,000 m · vs. \(date)")
        #expect(TargetPickerRules.referenceSummary(opponent: .earlierWorkout, reference: nil, level: nil, locale: english)
                == "Choose a workout")
        #expect(TargetPickerRules.rowDateLine(workout, level: 10, locale: british, timeZone: utc) == "\(date) · Level 10")
        #expect(TargetPickerRules.rowDateLine(workout, level: nil, locale: british, timeZone: utc) == date)
        #expect(date.contains("2026") || date.contains(String(Calendar.current.component(.year, from: workout.startDate))))
    }
}
