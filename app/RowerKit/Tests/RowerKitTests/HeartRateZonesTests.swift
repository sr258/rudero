import Testing
@testable import RowerKit

struct HeartRateZonesTests {
    let zones = HeartRateZones(maxHR: 190)

    @Test func lowerBounds() {
        #expect(zones.lowerBounds == [95, 114, 133, 152, 171])
    }

    @Test func zoneAtEachBound() {
        for (i, bound) in zones.lowerBounds.enumerated() {
            #expect(zones.zone(for: bound) == i + 1)
            #expect(zones.zone(for: bound - 1) == (i == 0 ? nil : i))
        }
    }

    @Test func belowAndAbove() {
        #expect(zones.zone(for: 60) == nil)
        #expect(zones.zone(for: 200) == 5)
    }

    @Test func ranges() {
        #expect(zones.range(of: 1) == 95...113)
        #expect(zones.range(of: 4) == 152...170)
        #expect(zones.range(of: 5) == 171...190)
    }

    @Test func secondsInZones() {
        let samples = [
            WorkoutSample(t: 0, distance: 0, strokes: 0, calories: 0, hr: nil),
            WorkoutSample(t: 1, distance: 0, strokes: 0, calories: 0, hr: 0),
            WorkoutSample(t: 2, distance: 0, strokes: 0, calories: 0, hr: 80),
            WorkoutSample(t: 3, distance: 0, strokes: 0, calories: 0, hr: 100),
            WorkoutSample(t: 4, distance: 0, strokes: 0, calories: 0, hr: 120),
            WorkoutSample(t: 5, distance: 0, strokes: 0, calories: 0, hr: 120),
            WorkoutSample(t: 6, distance: 0, strokes: 0, calories: 0, hr: 195),
        ]
        #expect(zones.secondsInZones(samples) == [1, 1, 2, 0, 0, 1])
        #expect(zones.secondsInZones([]) == [0, 0, 0, 0, 0, 0])
    }

    @Test func zoneNames() {
        let names: [ZoneName] = [.veryLight, .light, .moderate, .hard, .maximum]
        for (i, name) in names.enumerated() { #expect(HeartRateZones.name(of: i + 1) == name) }
        #expect(HeartRateZones.name(of: 0) == .veryLight)
        #expect(HeartRateZones.name(of: 9) == .maximum)
    }
}
