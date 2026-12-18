import Foundation
import Testing
@testable import RowerKit

struct IntervalWorkoutTests {
    private func workout(_ repetitions: Int) -> IntervalWorkout {
        IntervalWorkout(repetitions: repetitions,
                        work: IntervalPhase(length: .time(seconds: 60), level: 10),
                        rest: IntervalPhase(length: .distance(meters: 200)))
    }

    @Test func singleRepetitionIsOneWorkPhase() {
        let phases = workout(1).phases
        #expect(phases.count == 1)
        #expect(phases[0] == PlannedPhase(index: 0, isWork: true, repetition: 1,
                                          phase: IntervalPhase(length: .time(seconds: 60), level: 10)))
    }

    /// 8 repetitions: 2 × 8 − 1 = 15 phases, work and rest alternating, ending with work.
    @Test func eightRepetitionsAlternate() {
        let w = workout(8)
        let phases = w.phases
        #expect(phases.count == 15)
        #expect(phases.map(\.index) == Array(0..<15))
        #expect(phases.map(\.isWork) == (0..<15).map { $0 % 2 == 0 })
        #expect(phases.map(\.repetition) == [1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8])
        #expect(phases.allSatisfy { $0.phase == ($0.isWork ? w.work : w.rest) })
    }

    @Test func presets() {
        let p = IntervalWorkout.presets
        #expect(p.count == 5)
        #expect(Set(p.map(\.id)).count == 5)
        #expect(p.map(\.repetitions) == [8, 10, 4, 6, 3])
        #expect(p.map(\.work.length) == [.time(seconds: 60), .time(seconds: 30), .time(seconds: 240),
                                         .distance(meters: 500), .distance(meters: 2_000)])
        #expect(p.map(\.rest.length) == [.time(seconds: 60), .time(seconds: 30), .time(seconds: 180),
                                         .time(seconds: 90), .time(seconds: 300)])
        #expect(p.allSatisfy { $0.name.isEmpty })
        #expect(p.allSatisfy { $0.work.level == nil && $0.rest.level == nil })
        #expect(p.allSatisfy { $0.work.strokeRate == nil && $0.rest.strokeRate == nil })
        // Fixed ids: stable across launches.
        #expect(IntervalWorkout.presets.map(\.id) == p.map(\.id))
    }

    @Test func presetsAreWithinTheRanges() {
        for w in IntervalWorkout.presets {
            #expect(IntervalWorkout.repetitionRange.contains(w.repetitions))
            switch w.work.length {
            case .time(let s): #expect(IntervalWorkout.workSeconds.contains(s))
            case .distance(let m): #expect(IntervalWorkout.workMeters.contains(m))
            }
            switch w.rest.length {
            case .time(let s): #expect(IntervalWorkout.restSeconds.contains(s))
            case .distance(let m): #expect(IntervalWorkout.restMeters.contains(m))
            }
        }
    }

    @Test func targetRoundTripsThroughJSON() throws {
        var w = workout(4)
        w.name = "Hills"
        w.rest.strokeRate = 18
        let target = SessionTarget.intervals(w)
        let data = try JSONEncoder().encode(target)
        #expect(try JSONDecoder().decode(SessionTarget.self, from: data) == target)
    }

    @Test func storedTargetsStillDecode() throws {
        let data = Data(#"[{"distance":{"meters":2000}},{"time":{"seconds":600}}]"#.utf8)
        #expect(try JSONDecoder().decode([SessionTarget].self, from: data)
                == [.distance(meters: 2_000), .time(seconds: 600)])
    }
}
