import Foundation
import RowerKit
import Testing
@testable import Rower

/// Progress bar fractions (S09c Decision 19): clock driven for time targets, 1.5 s extrapolation cap.
@MainActor struct ProgressFractionTests {
    private let received = Date(timeIntervalSinceReferenceDate: 1_000)

    private func snapshot(elapsed: Int, phase: SessionPhase = .running, progress: Double? = nil) -> SessionSnapshot {
        Fixtures.snapshot(phase: phase, elapsed: .seconds(elapsed), target: .time(seconds: 100), progress: progress)
    }

    private func value(_ snapshot: SessionSnapshot, after seconds: Double, target: SessionTarget? = .time(seconds: 100)) -> Double {
        ProgressFraction.value(target: target, snapshot: snapshot, receivedAt: received,
                               now: received.addingTimeInterval(seconds))
    }

    @Test func runningValueGrowsMonotonically() {
        let snap = snapshot(elapsed: 40)
        let values = (0...14).map { value(snap, after: Double($0) / 10) }
        #expect(values.first == 0.4)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(abs(values.last! - 0.414) < 1e-9)
    }

    @Test func extrapolationStopsAtOneAndAHalfSeconds() {
        let snap = snapshot(elapsed: 40)
        #expect(value(snap, after: 1.5) == value(snap, after: 30))
        #expect(abs(value(snap, after: 30) - 0.415) < 1e-9)
    }

    @Test func pausedAndEndedValueIsFrozen() {
        for phase in [SessionPhase.paused(.user), .paused(.auto), .ended(.user), .ready] {
            let snap = snapshot(elapsed: 40, phase: phase)
            #expect(value(snap, after: 0) == 0.4)
            #expect(value(snap, after: 1.2) == 0.4)
        }
    }

    @Test func valueIsClamped() {
        #expect(value(snapshot(elapsed: 100), after: 1) == 1)
        #expect(value(snapshot(elapsed: 150), after: 0) == 1)
        // A clock that is behind the receive time does not run backwards.
        #expect(value(snapshot(elapsed: 0), after: -5) == 0)
    }

    @Test func distanceTargetFollowsTheSnapshot() {
        let snap = Fixtures.ghostSnapshot(own: 0.62)
        #expect(value(snap, after: 1, target: .distance(meters: 2_000)) == 0.62)
        #expect(!ProgressFraction.isTimeBased(.distance(meters: 2_000)))
        #expect(ProgressFraction.isTimeBased(.time(seconds: 60)))
    }

    @Test func intervalTimePhaseRunsOnFromTheSnapshot() {
        let workout = Fixtures.timedIntervals   // 60 s work and rest
        let status = Fixtures.intervalWork
        let snap = Fixtures.snapshot(elapsed: .seconds(30), target: .intervals(workout), progress: nil, remaining: nil,
                                     interval: status)
        let base = ProgressFraction.intervalValue(status: status, target: .intervals(workout), snapshot: snap,
                                                  receivedAt: received, now: received)
        let later = ProgressFraction.intervalValue(status: status, target: .intervals(workout), snapshot: snap,
                                                   receivedAt: received, now: received.addingTimeInterval(1))
        #expect(base == status.progress)
        #expect(later > base)
        #expect(ProgressFraction.intervalValue(status: status, target: nil, snapshot: snap, receivedAt: received,
                                               now: received.addingTimeInterval(1)) == status.progress)
    }

    @Test func backwardsMovementDoesNotAnimate() {
        #expect(ProgressFraction.animates(from: 0.3, to: 0.4))
        #expect(ProgressFraction.animates(from: 0.3, to: 0.3))
        #expect(!ProgressFraction.animates(from: 0.4, to: 0.3))
    }
}
