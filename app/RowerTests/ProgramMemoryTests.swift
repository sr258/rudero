import Foundation
import Testing
import RowerKit
@testable import Rower

/// Remembered program settings (UC-11 AC2, AC3) and interval copy names (UC-10 AC2).
struct ProgramMemoryTests {
    private func defaults() -> UserDefaults {
        let name = "ProgramMemoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsAreFifteenMinutesAndTheMiddleOfTheRange() {
        let program = ResistanceProgram.classic[0]
        let run = ProgramMemory.run(for: program, range: 1...24, defaults: defaults())
        #expect(run == ProgramRun(programID: 0, minutes: 15, peakLevel: 12))
        #expect(ProgramMemory.run(for: program, range: 1...16, defaults: defaults()).peakLevel == 8)
    }

    /// S06 C1 K2: one shared last-used duration and highest level for all programs.
    @Test func rememberedValuesAreSharedAndClampedOnUse() {
        let store = defaults()
        ProgramMemory.remember(ProgramRun(programID: 3, minutes: 42, peakLevel: 20), defaults: store)
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[3], range: 1...24, defaults: store)
                == ProgramRun(programID: 3, minutes: 42, peakLevel: 20))
        // Another program uses the same values.
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[0], range: 1...24, defaults: store)
                == ProgramRun(programID: 0, minutes: 42, peakLevel: 20))
        // A smaller device range clamps the remembered highest level.
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[0], range: 1...16, defaults: store).peakLevel == 16)
        // Out-of-range stored minutes are clamped to 10...99.
        store.set(500, forKey: ProgramMemory.minutesKey)
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[0], range: 1...24, defaults: store).minutes == 99)
        store.set(3, forKey: ProgramMemory.minutesKey)
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[0], range: 1...24, defaults: store).minutes == 10)
    }

    @Test func copyNameUsesTheDisplayNameAndIsLimitedTo40Characters() {
        var workout = IntervalWorkout.new
        #expect(IntervalFormat.copyName(of: workout) == "8 × 1:00 / 1:00 copy")
        workout.name = "Sprints"
        #expect(IntervalFormat.copyName(of: workout) == "Sprints copy")
        workout.name = String(repeating: "a", count: 40)
        #expect(IntervalFormat.copyName(of: workout) == String(repeating: "a", count: 40))
        let distance = IntervalWorkout(repetitions: 3, work: IntervalPhase(length: .distance(meters: 2_000)),
                                       rest: IntervalPhase(length: .time(seconds: 300)))
        #expect(IntervalFormat.displayString(distance) == "3 × \(LiveMetric.formatCount(2_000)) m / 5:00")
    }

    /// Start remembers (`ProgramMemory.remember`), Back does not call it: the stored values stay.
    @Test func nothingIsRememberedUntilStartCallsRemember() {
        let store = defaults()
        let program = ResistanceProgram.classic[0]
        #expect(store.object(forKey: ProgramMemory.minutesKey) == nil)
        #expect(ProgramMemory.run(for: program, range: 1...24, defaults: store).minutes == 15)
        ProgramMemory.remember(ProgramRun(programID: 0, minutes: 16, peakLevel: 12), defaults: store)
        #expect(ProgramMemory.run(for: ResistanceProgram.classic[1], range: 1...24, defaults: store).minutes == 16)
    }

    @Test func rowLabelsShowStructureAndLevels() {
        var workout = IntervalWorkout(repetitions: 9, work: IntervalPhase(length: .distance(meters: 500)),
                                      rest: IntervalPhase(length: .time(seconds: 60)))
        #expect(IntervalFormat.displayString(workout) == "9 × 500 m / 1:00")
        #expect(IntervalFormat.levelHintString(workout) == nil)
        workout.work.level = 12
        #expect(IntervalFormat.levelHintString(workout) == "Levels 12 / –")
        workout.rest.level = 4
        #expect(IntervalFormat.levelHintString(workout) == "Levels 12 / 4")
        #expect(IntervalFormat.copyName(of: IntervalWorkout.presets[0])
                == IntervalFormat.displayString(IntervalWorkout.presets[0]) + " copy")
    }

    @Test func editorDefaultsForDistanceAndOwnLevel() {
        #expect(IntervalEditorDefaults.meters(isWork: true) == 500)
        #expect(IntervalEditorDefaults.meters(isWork: false) == 200)
        #expect(IntervalEditorDefaults.level(isWork: true, range: 1...24) == 12)
        #expect(IntervalEditorDefaults.level(isWork: false, range: 1...24) == 6)
        #expect(IntervalEditorDefaults.level(isWork: true, range: 1...8) == 8)
    }
}
