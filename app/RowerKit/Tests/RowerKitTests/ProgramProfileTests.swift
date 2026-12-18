import Testing
@testable import RowerKit

struct ProgramProfileTests {
    private func p(_ x: Double, _ level: Int) -> ProgramProfile.Point { .init(x: x, level: level) }

    @Test func fullOutlineIsContinuousSteps() {
        #expect(ProgramProfile.outline(levels: [2, 4, 3]) ==
                [p(0, 2), p(1, 2), p(1, 4), p(2, 4), p(2, 3), p(3, 3)])
    }

    @Test func equalNeighboursShareTheirCorner() {
        #expect(ProgramProfile.outline(levels: [5, 5]) == [p(0, 5), p(1, 5), p(2, 5)])
    }

    @Test func splitAtPositionCoversTheWholeProfileOnce() {
        let levels = [2, 4, 3]
        #expect(ProgramProfile.outline(levels: levels, to: 1.5) == [p(0, 2), p(1, 2), p(1, 4), p(1.5, 4)])
        #expect(ProgramProfile.outline(levels: levels, from: 1.5) == [p(1.5, 4), p(2, 4), p(2, 3), p(3, 3)])
    }

    @Test func splitOnASegmentBoundary() {
        #expect(ProgramProfile.outline(levels: [2, 4], to: 1) == [p(0, 2), p(1, 2)])
        #expect(ProgramProfile.outline(levels: [2, 4], from: 1) == [p(1, 4), p(2, 4)])
    }

    @Test func emptyAndClampedRanges() {
        #expect(ProgramProfile.outline(levels: [2, 4], to: 0).isEmpty)
        #expect(ProgramProfile.outline(levels: [2, 4], from: 2).isEmpty)
        #expect(ProgramProfile.outline(levels: [], from: 0).isEmpty)
        #expect(ProgramProfile.outline(levels: [2, 4], from: -3, to: 9) == ProgramProfile.outline(levels: [2, 4]))
    }

    @Test func positionFromElapsedTime() {
        let run = ProgramRun(programID: 0, minutes: 10, peakLevel: 12) // 30 s segments
        #expect(run.position(elapsedSeconds: 0) == 0)
        #expect(run.position(elapsedSeconds: 285) == 9.5)
        #expect(run.position(elapsedSeconds: 600) == 20)
        #expect(run.position(elapsedSeconds: 900) == 20)
        #expect(run.position(elapsedSeconds: -5) == 0)
    }

    // MARK: - Rowed levels (summary/detail)

    private let run = ProgramRun(programID: 0, minutes: 10, peakLevel: 12) // 30 s segments
    private var planned: [Int] { ResistanceProgram.classic[0].levels(peak: 12, range: 1...24) }

    private func samples(_ seconds: ClosedRange<Int>, level: (Int) -> Int?) -> [WorkoutSample] {
        seconds.map { WorkoutSample(t: $0, distance: 0, strokes: 0, calories: 0, level: level($0)) }
    }

    @Test func rowedLevelsWithoutSamplesArePlanned() {
        #expect(ProgramProfile.rowedLevels(program: .classic[0], run: run, samples: []) == planned)
        // Manual rower: no levels recorded.
        #expect(ProgramProfile.rowedLevels(program: .classic[0], run: run,
                                           samples: samples(1...600) { _ in nil }) == planned)
    }

    @Test func rowedLevelsIncludeTheOffset() {
        // Rowed the whole program with offset +2 from the start.
        let rowed = samples(1...600) { self.planned[self.run.segment(atSeconds: $0)] + 2 }
        #expect(ProgramProfile.rowedLevels(program: .classic[0], run: run, samples: rowed) == planned.map { $0 + 2 })
    }

    @Test func rowedLevelsTakeTheLastLevelOfASegment() {
        // Offset +3 pressed in the middle of segment 0, workout ended after segment 1.
        let rowed = samples(1...59) { $0 < 15 ? self.planned[0] : self.planned[$0 / 30] + 3 }
        let levels = ProgramProfile.rowedLevels(program: .classic[0], run: run, samples: rowed)
        #expect(levels[0] == planned[0] + 3)
        #expect(levels[1] == planned[1] + 3)
        // Segments not reached: the planned shape with the last offset.
        #expect(Array(levels[2...]) == planned[2...].map { $0 + 3 })
    }

    @Test func rowedLevelsNeverBelowOneAndPeakAbove24() {
        let low = samples(1...29) { _ in 1 }
        let levels = ProgramProfile.rowedLevels(program: .classic[0], run: run, samples: low)
        #expect(levels.allSatisfy { $0 >= 1 })
        // A device with more than 24 levels: the peak is not clipped.
        let high = ProgramRun(programID: 0, minutes: 10, peakLevel: 30)
        #expect(ProgramProfile.rowedLevels(program: .classic[0], run: high, samples: []).max() == 30)
    }
}
