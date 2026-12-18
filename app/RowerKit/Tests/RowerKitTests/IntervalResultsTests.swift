import Testing
@testable import RowerKit

private func s(_ t: Int, _ d: Int, _ phase: Int?, spm: Int? = nil, hr: Int? = nil) -> WorkoutSample {
    WorkoutSample(t: t, distance: d, strokes: 0, calories: 0, spm: spm, hr: hr, phase: phase)
}

struct IntervalResultsTests {
    /// Two 3 s work phases with a 2 s rest in between, stamped like the recorder does: the sample
    /// at a boundary second already carries the next phase.
    private let samples = [
        s(1, 10, 0, spm: 24, hr: 100), s(2, 20, 0, spm: 26, hr: 110),
        s(3, 30, 1, spm: 0, hr: 120), s(4, 33, 1, spm: 0, hr: 118),
        s(5, 36, 2, spm: 30, hr: 130), s(6, 46, 2, spm: 30, hr: 140), s(7, 56, 2, spm: 30, hr: 150),
        s(8, 70, 2, spm: 30, hr: 160),
    ]

    @Test func workPhasesOnly() {
        let r = IntervalResults.workPhases(samples: samples)
        #expect(r.count == 2)
        #expect(r.map(\.number) == [1, 2])
        // First phase counts from 0 to the first rest sample (t 3, 30 m); the second from its
        // first sample (t 5, 36 m) to the last sample.
        #expect(r[0].seconds == 3 && r[0].meters == 30)
        #expect(r[1].seconds == 3 && r[1].meters == 34)
        #expect(r[0].averagePace == .seconds(50))
        #expect(r[0].averageSPM == 25 && r[0].averageHR == 105)
        #expect(r[1].averageHR == 145)
    }

    /// Engine and recorder together: every timed work phase reports its full length.
    @Test func recordedTimedPhasesHaveFullLength() throws {
        let workout = IntervalWorkout(repetitions: 3, work: IntervalPhase(length: .time(seconds: 10)),
                                      rest: IntervalPhase(length: .time(seconds: 5)))
        var totals = CounterAccumulator()
        var strokes = 0, distance = 0
        func reading() -> RowerReading {
            totals.add(distanceMeters: distance, calories: 0, strokeCount: strokes)
            return RowerReading(strokeRate: 24, strokeCount: strokes, distanceMeters: distance,
                                calories: 0, gripHeartRate: nil, consoleRunState: nil, consoleLevel: nil,
                                levelChangedAtConsole: false, totals: totals)
        }
        var engine = SessionEngine(target: .intervals(workout), level: 9, levelRange: 1...24,
                                   kind: .motorised, autoPause: false, reading: reading(), at: .zero)
        engine.start(at: .zero)
        var recorder = WorkoutRecorder()
        var ms = 0
        while engine.result == nil, ms < 60_000 {
            ms += 250
            strokes += 1
            distance += 1
            let at = Duration.milliseconds(ms)
            engine.update(reading: reading(), connected: true, levelRange: 1...24, kind: .motorised, at: at)
            recorder.record(engine.snapshot(at: at), kind: .motorised)
        }
        recorder.finish(engine.snapshot(at: .milliseconds(ms)), kind: .motorised)
        let r = IntervalResults.workPhases(samples: recorder.samples)
        #expect(r.map(\.seconds) == [10, 10, 10])
        // The reading at the final boundary is not counted any more (the engine ends first).
        #expect(r.prefix(2).map(\.meters) == [40, 40] && (39...40).contains(r[2].meters))
    }

    @Test func noPhaseGivesEmpty() {
        #expect(IntervalResults.workPhases(samples: [s(1, 5, nil), s(2, 10, nil)]).isEmpty)
        #expect(IntervalResults.workPhases(samples: []).isEmpty)
    }

    @Test func zeroMetersHasNoPace() {
        let r = IntervalResults.workPhases(samples: [s(1, 0, 0), s(2, 0, 0)])
        #expect(r.first?.averagePace == nil)
    }
}
