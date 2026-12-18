import Foundation
import Testing
@testable import RowerKit

struct HistorySectionTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = firstWeekday
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    private func summary(_ date: String, meters: Int, target: SessionTarget? = nil) -> WorkoutSummary {
        let formatter = ISO8601DateFormatter()
        return WorkoutSummary(id: UUID(), startDate: formatter.date(from: date)!, target: target, targetReached: false,
                              elapsed: .seconds(600), distanceMeters: meters, strokes: 0, calories: 0,
                              averagePace: nil, averageSPM: nil, maxSPM: nil, averageHR: nil, maxHR: nil)
    }

    // 2026-11-15 is a Sunday, 2026-11-16 a Monday, 2026-11-22 a Sunday.
    private var workouts: [WorkoutSummary] {
        [summary("2026-11-15T10:00:00Z", meters: 1000), summary("2026-11-16T10:00:00Z", meters: 2000),
         summary("2026-11-22T10:00:00Z", meters: 3000), summary("2026-11-10T10:00:00Z", meters: 500)]
    }

    @Test func mondayWeeks() {
        let sections = HistorySection.group(workouts, calendar: calendar(firstWeekday: 2))
        #expect(sections.map(\.totalDistance) == [5000, 1500])
        #expect(sections.map(\.items.count) == [2, 2])
        #expect(sections[0].items.map(\.distanceMeters) == [3000, 2000])
    }

    @Test func sundayWeeks() {
        let sections = HistorySection.group(workouts, calendar: calendar(firstWeekday: 1))
        // Sun 15 Nov starts a week with Mon 16 and Sun 22 falls into the next.
        #expect(sections.map(\.totalDistance) == [3000, 3000, 500])
        #expect(sections[0].items.count == 1)
    }

    @Test func typeFilter() {
        let mixed = workouts + [summary("2026-11-17T10:00:00Z", meters: 700, target: .distance(meters: 700)),
                                summary("2026-11-03T10:00:00Z", meters: 900, target: .distance(meters: 900))]
        let distance = HistorySection.group(mixed, type: .distance, calendar: calendar(firstWeekday: 2))
        #expect(distance.map(\.totalDistance) == [700, 900])
        #expect(HistorySection.group(mixed, type: .justRow, calendar: calendar(firstWeekday: 2))
            .map(\.totalDistance) == [5000, 1500])
        #expect(HistorySection.group(mixed, type: .strokes, calendar: calendar(firstWeekday: 2)).isEmpty)
        #expect(HistorySection.group(mixed, calendar: calendar(firstWeekday: 2)).map(\.totalDistance) == [5700, 1500, 900])
    }

    /// Sorted input (the store's order) gives the same sections as unsorted input.
    @Test func sortedAndUnsortedInputAgree() {
        let cal = calendar(firstWeekday: 2)
        let unsorted = workouts
        let sorted = unsorted.sorted { $0.startDate > $1.startDate }
        #expect(HistorySection.group(sorted, calendar: cal) == HistorySection.group(unsorted, calendar: cal))
    }

    /// 1,000 generated workouts one per day give one section per calendar week (NFR-04).
    @Test func thousandWorkouts() {
        let cal = calendar(firstWeekday: 2)
        let now = ISO8601DateFormatter().date(from: "2026-11-21T12:00:00Z")!
        let summaries = DemoWorkoutGenerator.bulk(count: 1000, now: now, calendar: cal).map(\.summary)
        let sections = HistorySection.group(summaries, calendar: cal)
        #expect(sections.reduce(0) { $0 + $1.items.count } == 1000)
        // Days 1...1000 before Sat 2026-11-21: Mon 16 Nov – Fri 20 Nov is a partial week (5),
        // 142 full weeks hold 994 days, the last day falls into one more week.
        #expect(sections.count == 144)
        #expect(sections.first?.items.count == 5)
        #expect(HistorySection.group(summaries, type: .distance, calendar: cal).reduce(0) { $0 + $1.items.count } == 200)
    }

    @Test func emptyInput() {
        #expect(HistorySection.group([], calendar: calendar(firstWeekday: 2)).isEmpty)
    }
}
