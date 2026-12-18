import Foundation
import Testing
@testable import RowerKit

struct RecentTargetsTests {
    @Test func removeKeepsOrderOfTheOthers() throws {
        var recents = RecentTargets(items: [.distance(meters: 2_000), .time(seconds: 600), .calories(100)])
        recents.remove(.time(seconds: 600))
        #expect(recents.items == [.distance(meters: 2_000), .calories(100)])
        // Removing a target that is not there changes nothing.
        recents.remove(.strokes(100))
        #expect(recents.items == [.distance(meters: 2_000), .calories(100)])
        // The stored form has the target gone.
        let decoded = try JSONDecoder().decode(RecentTargets.self, from: JSONEncoder().encode(recents))
        #expect(decoded == recents)
    }

    @Test func newestFirst() {
        var recents = RecentTargets()
        recents.add(.distance(meters: 2_000))
        recents.add(.time(seconds: 600))
        #expect(recents.items == [.time(seconds: 600), .distance(meters: 2_000)])
    }

    @Test func repeatedTargetMovesToFrontWithoutDuplicate() {
        var recents = RecentTargets()
        recents.add(.distance(meters: 2_000))
        recents.add(.calories(100))
        recents.add(.distance(meters: 2_000))
        #expect(recents.items == [.distance(meters: 2_000), .calories(100)])
    }

    @Test func keepsOnlyThree() {
        var recents = RecentTargets()
        for meters in [500, 1_000, 2_000, 5_000] { recents.add(.distance(meters: meters)) }
        #expect(recents.items == [.distance(meters: 5_000), .distance(meters: 2_000), .distance(meters: 1_000)])
    }

    @Test func sameValueOfDifferentTypeIsDistinct() {
        var recents = RecentTargets()
        recents.add(.calories(100))
        recents.add(.strokes(100))
        #expect(recents.items.count == 2)
    }

    @Test func codableRoundTrip() throws {
        var recents = RecentTargets()
        recents.add(.time(seconds: 1_200))
        recents.add(.strokes(250))
        recents.add(.calories(50))
        let data = try JSONEncoder().encode(recents)
        #expect(try JSONDecoder().decode(RecentTargets.self, from: data) == recents)
    }

    @Test func fourthDistinctTargetDropsTheOldest() throws {
        var recents = RecentTargets()
        recents.add(.strokes(1))
        recents.add(.strokes(2))
        recents.add(.strokes(3))
        recents.add(.strokes(4))
        #expect(recents.items.count == 3)
    }

    @Test func initKeepsOrderAndNormalizes() {
        let recents = RecentTargets(items: [.calories(50), .strokes(1), .calories(50), .time(seconds: 60), .distance(meters: 500)])
        #expect(recents.items == [.calories(50), .strokes(1), .time(seconds: 60)])
    }

    @Test func decodingNormalizesStoredData() throws {
        struct Stored: Encodable { var items: [SessionTarget] }
        let data = try JSONEncoder().encode(Stored(items: [.strokes(1), .strokes(1), .strokes(2), .strokes(3), .strokes(4)]))
        #expect(try JSONDecoder().decode(RecentTargets.self, from: data).items == [.strokes(1), .strokes(2), .strokes(3)])
    }

    /// Interval workouts are not recent targets (UC-06 AC4).
    @Test func intervalsAreIgnored() {
        var recents = RecentTargets()
        recents.add(.distance(meters: 2_000))
        recents.add(.intervals(IntervalWorkout.presets[0]))
        #expect(recents.items == [.distance(meters: 2_000)])
        let stored = RecentTargets(items: [.intervals(IntervalWorkout.presets[1]), .calories(50)])
        #expect(stored.items == [.calories(50)])
    }
}
