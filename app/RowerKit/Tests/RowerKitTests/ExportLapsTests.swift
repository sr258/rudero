import Foundation
import Testing
@testable import RowerKit

struct ExportLapsTests {
    private func sample(_ t: Int, phase: Int?, hr: Int? = nil, spm: Int? = nil) -> WorkoutSample {
        WorkoutSample(t: t, distance: t * 3, strokes: t, calories: t, spm: spm, hr: hr, phase: phase)
    }

    @Test func oneLapWithoutPhases() {
        let samples = (1...5).map { sample($0, phase: nil) }
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: samples)
        #expect(laps.count == 1)
        #expect(laps[0].startOffset == 0 && laps[0].seconds == 5 && laps[0].meters == 15)
        #expect(laps[0].samples.count == 5 && !laps[0].isRest)
    }

    @Test func fixtureHasThreeLaps() {
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: ExportFixture.samples)
        #expect(laps.map(\.startOffset) == [0, 4, 8])
        #expect(laps.map(\.seconds) == [4, 4, 4])
        #expect(laps.map(\.isRest) == [false, true, false])
        #expect(laps.map(\.meters) == [16, 8, 16])
        #expect(laps.map(\.calories) == [4, 4, 4])
        #expect(laps.map(\.strokes) == [8, 8, 8])
        #expect(laps.map(\.samples.count) == [4, 4, 4])
        #expect(laps.map(\.meters).reduce(0, +) == ExportFixture.summary.distanceMeters)
        // Lap 1: hr 122, nil (t = 3), 126, 128 -> mean 125 (rounded), max 128; spm 25, 26, 24, 0 -> active 25
        #expect(laps[0].averageHR == 125 && laps[0].maxHR == 128)
        #expect(laps[0].averageSPM == 25 && laps[0].maxSPM == 26)
        #expect(laps[1].averageSPM == 16 && laps[1].maxSPM == 16)
    }

    @Test func leadingNilPhaseSamplesJoinFirstRun() {
        let samples = [sample(1, phase: nil), sample(2, phase: nil), sample(3, phase: 0), sample(4, phase: 1)]
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: samples)
        #expect(laps.count == 2)
        #expect(laps[0].samples.map(\.t) == [1, 2, 3] && laps[0].seconds == 3)
        #expect(laps[1].samples.map(\.t) == [4] && laps[1].isRest)
    }

    @Test func nilPhaseInsideRunStaysInRun() {
        let samples = [sample(1, phase: 0), sample(2, phase: nil), sample(3, phase: 0), sample(4, phase: 1)]
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: samples)
        #expect(laps.map(\.samples.count) == [3, 1])
    }

    @Test func trailingNilPhaseSamplesJoinLastRun() {
        let samples = [sample(1, phase: 0), sample(2, phase: 1), sample(3, phase: nil), sample(4, phase: nil)]
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: samples)
        #expect(laps.map(\.samples.count) == [1, 3])
        #expect(laps.map(\.startOffset) == [0, 1] && laps.map(\.seconds) == [1, 3])
        #expect(laps.map(\.meters).reduce(0, +) == samples.last!.distance)
        #expect(laps[1].isRest)
    }

    @Test func lapWithoutSamplesUsesSummary() {
        let laps = ExportLaps.make(summary: ExportFixture.summary, samples: [])
        #expect(laps.count == 1)
        #expect(laps[0].seconds == 12 && laps[0].meters == ExportFixture.summary.distanceMeters)
        #expect(laps[0].calories == 12 && laps[0].strokes == 24)
        #expect(laps[0].averageHR == 135 && laps[0].maxSPM == 26 && laps[0].samples.isEmpty)
    }
}
