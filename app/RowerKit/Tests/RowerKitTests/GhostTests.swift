import Foundation
import Testing
@testable import RowerKit

struct GhostTests {
    private func sample(_ t: Int, _ d: Int) -> WorkoutSample { WorkoutSample(t: t, distance: d, strokes: 0, calories: 0) }

    private func summary(_ target: SessionTarget?, elapsed: Int, meters: Int, reached: Bool = true,
                         day: Int = 1, pace: Bool = true) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: Date(timeIntervalSince1970: Double(day) * 86_400), target: target,
                       targetReached: reached, elapsed: .seconds(elapsed), distanceMeters: meters, strokes: 0,
                       calories: 0, averagePace: pace && meters > 0 ? .seconds(elapsed) * 500 / meters : nil,
                       averageSPM: nil, maxSPM: nil, averageHR: nil, maxHR: nil)
    }

    private var reference: Ghost {
        Ghost(source: .reference(samples: [sample(10, 40), sample(20, 100)], finishSeconds: 20, finalDistance: 100))
    }

    @Test func referenceInterpolatesAndHolds() {
        #expect(reference.distance(at: 0) == 0)
        #expect(reference.distance(at: 5) == 20)
        #expect(reference.distance(at: 10) == 40)
        #expect(reference.distance(at: 15) == 70)
        #expect(reference.distance(at: 99) == 100)
    }

    @Test func fixedPaceDistance() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))
        #expect(ghost.distance(at: 60) == 250)
        #expect(ghost.distance(at: 0) == 0)
        #expect(ghost.finishSeconds(distance: 1000) == 240)
    }

    @Test func leadRounds() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 100))
        #expect(ghost.lead(ownDistance: 70, at: 10) == 20)
        #expect(ghost.lead(ownDistance: 90, at: 20) == -10)
        #expect(ghost.lead(ownDistance: 52, at: 10) == 2)
    }

    @Test func laneLength() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))
        #expect(ghost.laneLength(target: .distance(meters: 2000), ownDistance: 100) == 2000)
        #expect(ghost.laneLength(target: .distance(meters: 2000), ownDistance: 2010) == 2010)
        #expect(ghost.laneLength(target: .time(seconds: 600), ownDistance: 100) == 2500)
        #expect(ghost.laneLength(target: .time(seconds: 600), ownDistance: 3000) == 3000)
        #expect(ghost.laneLength(target: nil, ownDistance: 40) == 40)
    }

    @Test func referenceWithoutSamplesFallsBackToAveragePace() {
        let s = summary(.distance(meters: 500), elapsed: 121, meters: 500)
        let ghost = Ghost(reference: s, samples: [])
        #expect(ghost?.source == .fixedPace(secondsPer500: 121))
        #expect(Ghost(reference: summary(.distance(meters: 500), elapsed: 0, meters: 0), samples: []) == nil)
        let real = Ghost(reference: s, samples: [sample(20, 100), sample(10, 40)])
        #expect(real?.source == .reference(samples: [sample(10, 40), sample(20, 100)], finishSeconds: 121, finalDistance: 500))
    }

    @Test func candidatesFilterAndOrder() {
        let a = summary(.distance(meters: 2000), elapsed: 500, meters: 2000, day: 1)
        let b = summary(.time(seconds: 600), elapsed: 600, meters: 2000, day: 3)
        let list = [a, b,
                    summary(.distance(meters: 2000), elapsed: 500, meters: 1500, reached: false, day: 4),
                    summary(.calories(50), elapsed: 300, meters: 900, day: 5),
                    summary(nil, elapsed: 300, meters: 900, day: 6),
                    summary(.time(seconds: 60), elapsed: 60, meters: 0, day: 7),
                    summary(.time(seconds: 60), elapsed: 60, meters: 200, day: 8, pace: false)]
        #expect(GhostReferences.candidates(list) == [b, a])
    }

    @Test func bestsOrderAndTie() {
        let slow = summary(.distance(meters: 2000), elapsed: 520, meters: 2000, day: 1)
        let fast = summary(.distance(meters: 2000), elapsed: 500, meters: 2000, day: 2)
        let tie = summary(.distance(meters: 2000), elapsed: 500, meters: 2000, day: 3)
        let short = summary(.distance(meters: 500), elapsed: 110, meters: 500, day: 4)
        let t10 = summary(.time(seconds: 600), elapsed: 600, meters: 2400, day: 5)
        let t10b = summary(.time(seconds: 600), elapsed: 600, meters: 2300, day: 6)
        let t1 = summary(.time(seconds: 60), elapsed: 60, meters: 220, day: 7)
        let list = [slow, tie, fast, t10b, t1, short, t10]
        let bests = GhostReferences.bests(in: list, levels: [:])
        #expect(bests.map(\.key.target) == [.distance(meters: 500), .distance(meters: 2000),
                                            .time(seconds: 60), .time(seconds: 600)])
        #expect(bests.map(\.best.id) == [short.id, fast.id, t1.id, t10.id])
    }

    @Test func bestsPerLevel() {
        let slow8 = summary(.distance(meters: 2000), elapsed: 520, meters: 2000, day: 1)
        let fast10 = summary(.distance(meters: 2000), elapsed: 490, meters: 2000, day: 2)
        let fast8 = summary(.distance(meters: 2000), elapsed: 500, meters: 2000, day: 3)
        let none = summary(.distance(meters: 2000), elapsed: 530, meters: 2000, day: 4)
        let t8 = summary(.time(seconds: 600), elapsed: 600, meters: 2400, day: 5)
        let bests = GhostReferences.bests(in: [slow8, fast10, fast8, none, t8],
                                          levels: [slow8.id: 8, fast10.id: 10, fast8.id: 8, t8.id: 8])
        #expect(bests.map(\.key.level) == [nil, 8, 10, 8])
        #expect(bests.map(\.best.id) == [none.id, fast8.id, fast10.id, t8.id])
    }

    @Test func ghostCarriesLevelSchedule() {
        let s = summary(.distance(meters: 500), elapsed: 121, meters: 500)
        let withLevels = Ghost(reference: s, samples: [WorkoutSample(t: 10, distance: 40, strokes: 5, calories: 1, level: 7)])
        #expect(withLevels?.levelSchedule?.level(atSecond: 0) == 7)
        let manual = Ghost(reference: s, samples: [WorkoutSample(t: 10, distance: 40, strokes: 5, calories: 1)])
        #expect(manual?.levelSchedule == nil)
        #expect(Ghost(source: .fixedPace(secondsPer500: 120)).levelSchedule == nil)
        #expect(Ghost(reference: s, samples: [])?.levelSchedule == nil)
    }

    @Test func resultForDistanceTarget() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))   // 2000 m in 480 s
        let target = SessionTarget.distance(meters: 2000)
        #expect(GhostResult.make(summary: summary(target, elapsed: 470, meters: 2000), ghost: ghost)
                == .beaten(by: .seconds(10)))
        #expect(GhostResult.make(summary: summary(target, elapsed: 485, meters: 2000), ghost: ghost)
                == .behind(by: .seconds(5)))
        #expect(GhostResult.make(summary: summary(target, elapsed: 480, meters: 2000), ghost: ghost) == .level)
        #expect(GhostResult.make(summary: summary(target, elapsed: 300, meters: 1000, reached: false), ghost: ghost)
                == .notFinished)
    }

    @Test func resultForTimeTarget() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))   // 250 m in 60 s
        let target = SessionTarget.time(seconds: 60)
        #expect(GhostResult.make(summary: summary(target, elapsed: 60, meters: 262), ghost: ghost)
                == .beaten(by: .meters(12)))
        #expect(GhostResult.make(summary: summary(target, elapsed: 60, meters: 240), ghost: ghost)
                == .behind(by: .meters(10)))
        #expect(GhostResult.make(summary: summary(target, elapsed: 60, meters: 250), ghost: ghost) == .level)
    }

    @Test func distanceResultIgnoresOvershoot() {
        // The last packet takes the user to 2004 m; the ghost still races to 2000 m (480 s).
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))
        let target = SessionTarget.distance(meters: 2000)
        #expect(GhostResult.make(summary: summary(target, elapsed: 480, meters: 2004), ghost: ghost) == .level)
        #expect(GhostResult.make(summary: summary(target, elapsed: 481, meters: 2004), ghost: ghost)
                == .behind(by: .seconds(1)))
    }

    @Test func resultForOtherTargetsIsNotFinished() {
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))
        #expect(GhostResult.make(summary: summary(.calories(50), elapsed: 300, meters: 900), ghost: ghost)
                == .notFinished)
        #expect(GhostResult.make(summary: summary(nil, elapsed: 300, meters: 900), ghost: ghost) == .notFinished)
    }

    @Test func referenceWithSampleAtZeroAndRepeatedTime() {
        let ghost = Ghost(source: .reference(samples: [sample(0, 0), sample(1, 4), sample(1, 5), sample(3, 11)],
                                             finishSeconds: 3, finalDistance: 11))
        #expect(ghost.distance(at: 0.5) == 2)
        #expect(ghost.distance(at: 1) == 4)
        #expect(ghost.distance(at: 2) == 8)
        #expect(ghost.distance(at: 3) == 11)
        #expect(ghost.distance(at: -1) == 0)
        #expect(Ghost(source: .reference(samples: [], finishSeconds: 0, finalDistance: 0)).distance(at: 5) == 0)
    }

    @Test func resultAgainstReference() {
        let target = SessionTarget.distance(meters: 100)
        #expect(GhostResult.make(summary: summary(target, elapsed: 19, meters: 100), ghost: reference)
                == .beaten(by: .seconds(1)))
    }
}
