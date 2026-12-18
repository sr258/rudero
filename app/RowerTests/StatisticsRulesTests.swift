import Foundation
import RowerKit
import Testing
@testable import Rower

@MainActor
struct StatisticsRulesTests {
    private func summary(target: SessionTarget?, seconds: Double, meters: Int, id: UInt8 = 1) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(uuid: (id, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 7)),
            startDate: Date(timeIntervalSince1970: 1_700_000_000), target: target, targetReached: true,
            elapsed: .seconds(seconds), distanceMeters: meters, strokes: 100, calories: 50,
            averagePace: .seconds(120), averageSPM: 24, maxSPM: 30, averageHR: nil, maxHR: nil)
    }

    @Test func distanceBestShowsTimeWithTenths() {
        let s = summary(target: .distance(meters: 2000), seconds: 492.34, meters: 2000)
        #expect(StatisticsRules.resultText(s, key: BestKey(target: .distance(meters: 2000), level: nil)) == "8:12.3")
        let long = summary(target: .distance(meters: 42195), seconds: 3 * 3600 + 5 * 60 + 7.96, meters: 42195)
        #expect(StatisticsRules.resultText(long, key: BestKey(target: .distance(meters: 42195), level: nil)) == "3:05:07.9")
    }

    @Test func timeBestShowsMeters() {
        let s = summary(target: .time(seconds: 1800), seconds: 1800, meters: 7512)
        let expected = LiveMetric.formatCount(7512) + " m"
        #expect(StatisticsRules.resultText(s, key: BestKey(target: .time(seconds: 1800), level: 10), locale: .current) == expected)
        #expect(StatisticsRules.resultText(s, key: BestKey(target: .time(seconds: 1800), level: 10), locale: Locale(identifier: "en_US")) == "7,512 m")
    }

    @Test func currentListIsDemoOrSaved() {
        let saved = [summary(target: nil, seconds: 60, meters: 200, id: 1)]
        let examples = DemoWorkoutGenerator.examples(now: Date())
        #expect(RootView.currentList(isDemo: false, saved: saved, examples: examples) == saved)
        #expect(RootView.currentList(isDemo: true, saved: saved, examples: examples) == examples.map(\.summary))
        #expect(RootView.currentList(isDemo: true, saved: saved, examples: []).isEmpty)
    }

    private var utcMonday: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test func periodTitles() throws {
        let gb = Locale(identifier: "en_GB")
        let now = date("2026-11-27T12:00:00Z")
        func title(_ period: StatsPeriod, _ at: Date) throws -> String {
            let interval = try #require(PeriodTotals.interval(period, containing: at, calendar: utcMonday))
            // Foundation puts thin spaces around the range dash.
            return StatisticsRules.periodTitle(interval, period: period, calendar: utcMonday, locale: gb)
                .replacingOccurrences(of: "\u{2009}", with: " ")
        }
        #expect(try title(.week, now) == "23 – 29 Nov 2026")
        #expect(try title(.week, date("2026-12-02T12:00:00Z")) == "30 Nov – 6 Dec 2026")
        #expect(try title(.month, now) == "November 2026")
        #expect(try title(.year, now) == "2026")
    }

    /// Narrow widths: the week across the year end on two lines, broken at the dash (S09 review).
    @Test func periodTitleLines() throws {
        let gb = Locale(identifier: "en_GB")
        let week = try #require(PeriodTotals.interval(.week, containing: date("2025-12-31T12:00:00Z"), calendar: utcMonday))
        #expect(StatisticsRules.periodTitleLines(week, period: .week, calendar: utcMonday, locale: gb)
            == ["29 Dec 2025 \u{2013}", "4 Jan 2026"])
        let month = try #require(PeriodTotals.interval(.month, containing: date("2026-11-27T12:00:00Z"), calendar: utcMonday))
        #expect(StatisticsRules.periodTitleLines(month, period: .month, calendar: utcMonday, locale: gb) == ["November 2026"])
    }

    @Test func tileValues() {
        let us = Locale(identifier: "en_US")
        let total = PeriodTotal(interval: DateInterval(start: .now, duration: 1), distanceMeters: 12_449,
                                seconds: 3 * 3600 + 5 * 60 + 59, workouts: 4, calories: 1_250)
        #expect(StatisticsRules.tileValue(total, metric: .distance, locale: us) == "12.4")
        #expect(StatisticsRules.tileValue(total, metric: .time, locale: us) == "3:05")
        #expect(StatisticsRules.tileValue(total, metric: .workouts, locale: us) == "4")
        #expect(StatisticsRules.tileValue(total, metric: .calories, locale: us) == "1,250")
        let empty = PeriodTotal(interval: total.interval)
        #expect(StatisticsRules.tileValue(empty, metric: .distance, locale: us) == "0.0")
        #expect(StatisticsRules.tileValue(empty, metric: .time, locale: us) == "0:00")
        #expect(StatisticsRules.axisLabel(0.5, metric: .time, locale: us) == "0:30")
        #expect(StatisticsRules.axisLabel(1.25, metric: .time, locale: us) == "1:15")
        #expect(StatisticsRules.axisLabel(2.5, metric: .distance, locale: us) == "2.5")
        #expect(StatisticsRules.axisLabel(3, metric: .workouts, locale: us) == "3")
        #expect(StatisticsRules.tileUnit(.workouts) == nil)
        #expect(StatisticsRules.tileUnit(.distance) == "km")
    }

    /// The arrows are enabled exactly while there is a previous / next period.
    @Test func arrowsEnabledInsideBounds() throws {
        let now = date("2026-11-27T12:00:00Z")
        var first = summary(target: nil, seconds: 60, meters: 200)
        first.startDate = date("2026-11-18T10:00:00Z")
        let current = try #require(PeriodTotals.page([first], period: .week, containing: now, now: now,
                                                     calendar: utcMonday))
        #expect(current.previous != nil)
        #expect(current.next == nil)
        let earliest = try #require(PeriodTotals.page([first], period: .week, containing: current.previous!,
                                                      now: now, calendar: utcMonday))
        #expect(earliest.previous == nil)
        #expect(earliest.next != nil)
        let alone = try #require(PeriodTotals.page([], period: .year, containing: now, now: now, calendar: utcMonday))
        #expect(alone.previous == nil && alone.next == nil)
    }

    @Test func galleryFirstPeriodIsClamped() throws {
        let page = try #require(Fixtures.statisticsPage(.month, containing: .distantPast))
        #expect(page.previous == nil)
        #expect(page.next != nil)
        #expect(page.total.workouts >= 1)
    }

    @Test func choiceKeysAreStable() {
        #expect(StatisticsScreen.periodKey == "statistics.period")
        #expect(StatisticsScreen.metricKey == "statistics.metric")
    }

    @Test func rowTitlesNameTargetAndLevel() {
        let en = Locale(identifier: "en_US")
        #expect(StatisticsRules.title(BestKey(target: .distance(meters: 2_500), level: 10), locale: en) == "2,500 m · Level 10")
        #expect(StatisticsRules.title(BestKey(target: .distance(meters: 2_000), level: nil), locale: en) == "2,000 m")
        #expect(StatisticsRules.title(BestKey(target: .time(seconds: 1_800), level: 8), locale: en) == "30 min · Level 8")
        #expect(StatisticsRules.title(BestKey(target: .time(seconds: 90), level: nil), locale: en) == "1:30")
        #expect(StatisticsRules.title(BestKey(target: .calories(300), level: 5), locale: en) == "300 kcal · Level 5")
        #expect(StatisticsRules.title(BestKey(target: .strokes(1_000), level: nil), locale: en) == "1,000 strokes")
    }

    @Test func groupsFollowTheTypeOrderAndSkipEmptyOnes() {
        let list = [summary(target: .strokes(100), seconds: 100, meters: 500, id: 1),
                    summary(target: .time(seconds: 600), seconds: 600, meters: 2_000, id: 2),
                    summary(target: .distance(meters: 500), seconds: 100, meters: 500, id: 3),
                    summary(target: .distance(meters: 500), seconds: 100, meters: 500, id: 4)]
        let levels = [list[0].id: 3, list[2].id: 8, list[3].id: 12]
        let groups = StatisticsRules.groups(PersonalBests.compute(list, levels: levels))
        #expect(groups.map(\.group) == [.distance, .time, .strokes])
        #expect(groups.map { $0.bests.count } == [2, 1, 1])
        #expect(StatisticsRules.groups([]).isEmpty)
    }

    @Test func fixtureBestsComeOnTwoLevels() {
        let keys = Fixtures.statisticsBests().map { $0.key }
        #expect(keys.contains(BestKey(target: .distance(meters: 2_000), level: 8)))
        #expect(keys.contains(BestKey(target: .distance(meters: 2_000), level: 10)))
        // The gallery progression shows several improvements at one level, none from level 8.
        let progression = Fixtures.progressionBest().progression
        #expect(progression.map { $0.elapsed } == [.seconds(505), .seconds(520), .seconds(560)])
    }
}
