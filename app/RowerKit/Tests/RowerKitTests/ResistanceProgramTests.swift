import Foundation
import Testing
@testable import RowerKit

struct ResistanceProgramTests {
    /// Literal copy of the 10 classic profiles (UC-11 AC1), independent of the production table.
    static let table: [(String, [Int])] = [
        ("Rising tide", [1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8, 8, 9, 10, 10, 11, 11]),
        ("Tide turn", [4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 10, 9, 8, 7, 7, 6, 6, 5, 5, 4]),
        ("Swell", [5, 6, 7, 8, 10, 10, 8, 7, 6, 6, 7, 8, 10, 10, 8, 7, 6, 6, 7, 8]),
        ("Choppy water", [1, 2, 4, 5, 4, 2, 1, 2, 4, 5, 4, 2, 1, 2, 4, 5, 6, 5, 3, 1]),
        ("Slack water", [10, 10, 9, 8, 7, 6, 5, 4, 3, 2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10]),
        ("Headwind", [2, 2, 3, 4, 5, 6, 7, 8, 8, 8, 8, 8, 8, 7, 6, 5, 4, 3, 2, 2]),
        ("Pyramid", [4, 4, 5, 6, 7, 8, 9, 10, 11, 12, 12, 11, 10, 9, 8, 7, 6, 5, 4, 4]),
        ("Rapids", [4, 4, 5, 6, 10, 10, 4, 4, 5, 6, 10, 10, 4, 4, 5, 6, 10, 10, 4, 4]),
        ("Upstream", [4, 4, 5, 6, 8, 10, 12, 12, 12, 12, 12, 12, 12, 12, 10, 8, 6, 5, 4, 4]),
        ("Power pieces", [1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15]),
    ]

    @Test func dataMatchesTable() {
        #expect(ResistanceProgram.classic.count == 10)
        for (index, program) in ResistanceProgram.classic.enumerated() {
            #expect(program.id == index)
            #expect(program.key == "pro_\(index)")
            #expect(program.nameEN == Self.table[index].0)
            #expect(program.values == Self.table[index].1)
            #expect(program.values.count == 20)
        }
    }

    @Test func scalingToPeak12() {
        let range = 1...24
        let mountain = ResistanceProgram.classic[0]
        let levels = mountain.levels(peak: 12, range: range)
        #expect(levels[0] == 1)      // value 1
        #expect(levels[10] == 7)     // value 6
        #expect(levels[19] == 12)    // value 11
        let uniform = ResistanceProgram.classic[9].levels(peak: 12, range: range)
        #expect(uniform[0] == 1)     // value 1
        #expect(uniform[2] == 12)    // value 15
        // value 8 of max 15 → 6.4 → 6 (Decision 7 table: 8 → 6 on a program with these values)
        let eight = ResistanceProgram(id: 99, key: "x", nameEN: "x", values: [1, 8, 15])
        #expect(eight.levels(peak: 12, range: range) == [1, 6, 12])
    }

    @Test func peakOneGivesAllOnes() {
        for program in ResistanceProgram.classic {
            #expect(program.levels(peak: 1, range: 1...24).allSatisfy { $0 == 1 })
        }
    }

    @Test func peakAboveRangeIsClamped() {
        let levels = ResistanceProgram.classic[0].levels(peak: 20, range: 1...16)
        #expect(levels.max() == 16)
        #expect(levels == ResistanceProgram.classic[0].levels(peak: 16, range: 1...16))
        #expect(ResistanceProgram.classic[0].levels(peak: 0, range: 1...24).max() == 1)
    }

    @Test func highestSegmentEqualsPeak() {
        for program in ResistanceProgram.classic {
            for peak in [1, 5, 12, 24] {
                #expect(program.levels(peak: peak, range: 1...24).max() == peak)
            }
        }
    }

    @Test func defaultPeak() {
        #expect(ResistanceProgram.defaultPeak(range: 1...24) == 12)
        #expect(ResistanceProgram.defaultPeak(range: 1...16) == 8)
    }

    @Test func offsetRange() {
        let mountain = ResistanceProgram.classic[0]
        let at12 = mountain.levels(peak: 12, range: 1...24)
        #expect(mountain.offsetRange(levels: at12, range: 1...24) == 0...12)
        let at24 = mountain.levels(peak: 24, range: 1...24)
        // Lowest segment is 24/11 = 2.18 → 2, so the profile can still move one level down.
        #expect(mountain.offsetRange(levels: at24, range: 1...24) == -1...0)
        // A profile that touches both bounds cannot move: Power pieces (1 … 15).
        let uniform = ResistanceProgram.classic[9]
        #expect(uniform.offsetRange(levels: uniform.levels(peak: 15, range: 1...15), range: 1...15) == 0...0)
    }

    /// S06 C1 K7: runs of equal levels count together.
    @Test func nextChangeSkipsEqualLevels() {
        let levels = [4, 4, 5, 5, 5, 3, 3]
        #expect(ProgramStatus.nextChange(levels: levels, after: 0)! == (2, 5))
        #expect(ProgramStatus.nextChange(levels: levels, after: 1)! == (2, 5))
        #expect(ProgramStatus.nextChange(levels: levels, after: 2)! == (5, 3))
        #expect(ProgramStatus.nextChange(levels: levels, after: 5) == nil)
        #expect(ProgramStatus.nextChange(levels: levels, after: 6) == nil)
        #expect(ProgramStatus.nextChange(levels: [], after: 0) == nil)
        // A flat profile has no change at all.
        #expect(ProgramStatus.nextChange(levels: [1, 1, 1], after: 0) == nil)
    }

    @Test func segmentSchedule() {
        let run = ProgramRun(programID: 0, minutes: 15, peakLevel: 12)
        #expect(run.segmentSeconds == 45)
        #expect(run.segment(atSeconds: 0) == 0)
        #expect(run.segment(atSeconds: 44) == 0)
        #expect(run.segment(atSeconds: 45) == 1)
        #expect(run.segment(atSeconds: 899) == 19)
        #expect(run.segment(atSeconds: 5000) == 19)
    }

    @Test func runIsCodable() throws {
        let target = SessionTarget.program(ProgramRun(programID: 3, minutes: 20, peakLevel: 9))
        let data = try JSONEncoder().encode(target)
        #expect(try JSONDecoder().decode(SessionTarget.self, from: data) == target)
        #expect(WorkoutType.of(target) == .program)
        var recents = RecentTargets()
        recents.add(target)
        #expect(recents.items.isEmpty)
    }
}
