import Foundation
import Testing
@testable import RowerKit

struct HealthWorkoutDataTests {
    private func summary(elapsed: Duration, distance: Int, calories: Int) -> WorkoutSummary {
        var s = ExportFixture.summary
        s.elapsed = elapsed
        s.distanceMeters = distance
        s.calories = calories
        return s
    }

    @Test func startAndEndFollowElapsed() {
        let data = HealthWorkoutData.make(summary: ExportFixture.summary, samples: ExportFixture.samples)
        #expect(data.start == ExportFixture.start)
        #expect(data.end == ExportFixture.start.addingTimeInterval(12))
    }

    @Test func fractionalElapsedIsKept() {
        let data = HealthWorkoutData.make(summary: summary(elapsed: .milliseconds(90_500), distance: 300, calories: 20),
                                          samples: [])
        #expect(data.end == ExportFixture.start.addingTimeInterval(90.5))
    }

    @Test func zeroElapsedEndsAtStart() {
        let data = HealthWorkoutData.make(summary: summary(elapsed: .zero, distance: 0, calories: 0), samples: [])
        #expect(data.end == data.start)
        #expect(data.heartRates.isEmpty)
    }

    @Test func heartRatesOnlyForSamplesWithHR() {
        let data = HealthWorkoutData.make(summary: ExportFixture.summary, samples: ExportFixture.samples)
        // Fixture: 12 samples, sample t == 3 has no HR, so 11 points.
        #expect(data.heartRates.count == 11)
        #expect(!data.heartRates.contains { $0.date == ExportFixture.start.addingTimeInterval(3) })
        #expect(data.heartRates.first == HeartRatePoint(date: ExportFixture.start.addingTimeInterval(1), bpm: 122))
        #expect(data.heartRates.last == HeartRatePoint(date: ExportFixture.start.addingTimeInterval(12), bpm: 144))
    }

    @Test func pausesCollapseSampleOffsetsMapOneToOne() {
        // Workout seconds skip the pause: t jumps from 2 to 3 although wall time passed in between.
        let samples = [
            WorkoutSample(t: 1, distance: 4, strokes: 1, calories: 1, hr: 100),
            WorkoutSample(t: 2, distance: 8, strokes: 2, calories: 1, hr: 101),
            WorkoutSample(t: 3, distance: 12, strokes: 3, calories: 2, hr: 102),
        ]
        let data = HealthWorkoutData.make(summary: summary(elapsed: .seconds(3), distance: 12, calories: 2),
                                          samples: samples)
        #expect(data.heartRates.map(\.date) == [1, 2, 3].map { ExportFixture.start.addingTimeInterval($0) })
        #expect(data.heartRates.map(\.bpm) == [100, 101, 102])
        #expect(data.end == ExportFixture.start.addingTimeInterval(3))
    }

    @Test func heartRatesOutsideTheWorkoutOrZeroAreDropped() {
        let samples = [
            WorkoutSample(t: 1, distance: 4, strokes: 1, calories: 1, hr: 0),
            WorkoutSample(t: 2, distance: 8, strokes: 2, calories: 1, hr: 110),
            WorkoutSample(t: 3, distance: 12, strokes: 3, calories: 2, hr: 111),
        ]
        let data = HealthWorkoutData.make(summary: summary(elapsed: .milliseconds(2_500), distance: 12, calories: 2),
                                          samples: samples)
        #expect(data.heartRates == [HeartRatePoint(date: ExportFixture.start.addingTimeInterval(2), bpm: 110)])
        #expect(data.heartRates.allSatisfy { $0.date >= data.start && $0.date <= data.end })
    }

    @Test func energyAndDistanceNilAtZero() {
        let zero = HealthWorkoutData.make(summary: summary(elapsed: .seconds(60), distance: 0, calories: 0), samples: [])
        #expect(zero.energyKcal == nil)
        #expect(zero.distanceMeters == nil)
        let some = HealthWorkoutData.make(summary: summary(elapsed: .seconds(60), distance: 250, calories: 15), samples: [])
        #expect(some.energyKcal == 15)
        #expect(some.distanceMeters == 250)
    }
}
