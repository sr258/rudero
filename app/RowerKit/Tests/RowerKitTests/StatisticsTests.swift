import Foundation
import Testing
@testable import RowerKit

struct StatisticsTests {
    private func calendar(firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = firstWeekday
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func summary(_ iso: String, meters: Int = 1000, seconds: Int = 600, calories: Int = 10,
                         target: SessionTarget? = nil, reached: Bool = false) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: date(iso), target: target, targetReached: reached,
                       elapsed: .seconds(seconds), distanceMeters: meters, strokes: 0, calories: calories,
                       averagePace: nil, averageSPM: nil, maxSPM: nil, averageHR: nil, maxHR: nil)
    }

    // 2026-11-27 is a Friday; Monday weeks start 2026-11-23, Sunday weeks 2026-11-22.
    private let now = ISO8601DateFormatter().date(from: "2026-11-27T12:00:00Z")!

    // MARK: Period totals

    @Test func weekPageHasSevenDaysAndTotals() throws {
        let page = try #require(PeriodTotals.page(
            [summary("2026-11-24T10:00:00Z", meters: 2000, seconds: 1800, calories: 50),
             summary("2026-11-29T23:59:00Z", meters: 500, seconds: 120, calories: 5),
             summary("2026-11-02T10:00:00Z")],
            period: .week, containing: now, now: now, calendar: calendar()))
        #expect(page.interval.start == date("2026-11-23T00:00:00Z"))
        #expect(page.interval.end == date("2026-11-30T00:00:00Z"))
        #expect(page.total.distanceMeters == 2500)
        #expect(page.total.seconds == 1920)
        #expect(page.total.workouts == 2)
        #expect(page.total.calories == 55)
        #expect(page.bars.count == 7)
        #expect(page.bars.first?.interval.start == date("2026-11-23T00:00:00Z"))
        #expect(page.bars.map(\.workouts) == [0, 1, 0, 0, 0, 0, 1])
        #expect(page.next == nil)
        #expect(page.previous != nil)
    }

    @Test func sundayFirstCalendarMovesBoundary() throws {
        let sunday = [summary("2026-11-22T10:00:00Z")]
        let monday = try #require(PeriodTotals.page(sunday, period: .week, containing: now, now: now,
                                                    calendar: calendar(firstWeekday: 2)))
        let sundayFirst = try #require(PeriodTotals.page(sunday, period: .week, containing: now, now: now,
                                                         calendar: calendar(firstWeekday: 1)))
        #expect(monday.total.workouts == 0)
        #expect(monday.previous != nil)
        #expect(sundayFirst.total.workouts == 1)
        #expect(sundayFirst.interval.start == date("2026-11-22T00:00:00Z"))
        #expect(sundayFirst.bars.first?.workouts == 1)
        #expect(sundayFirst.previous == nil)
    }

    @Test func monthBarsAreItsDays() throws {
        func days(_ iso: String) throws -> Int {
            try #require(PeriodTotals.page([], period: .month, containing: date(iso), now: date(iso),
                                           calendar: calendar())).bars.count
        }
        #expect(try days("2026-11-27T12:00:00Z") == 30)
        #expect(try days("2026-12-31T23:59:59Z") == 31)
        #expect(try days("2026-02-10T12:00:00Z") == 28)
        #expect(try days("2028-02-10T12:00:00Z") == 29)
    }

    @Test func yearBarsAreTwelveMonths() throws {
        let page = try #require(PeriodTotals.page(
            [summary("2026-01-01T00:00:00Z"), summary("2026-12-31T23:59:00Z"), summary("2025-12-31T23:59:00Z")],
            period: .year, containing: now, now: now, calendar: calendar()))
        #expect(page.bars.count == 12)
        #expect(page.bars.first?.interval.start == date("2026-01-01T00:00:00Z"))
        #expect(page.bars.last?.interval.start == date("2026-12-01T00:00:00Z"))
        #expect(page.bars.map(\.workouts) == [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        #expect(page.total.workouts == 2)
    }

    @Test func navigationRunsFromFirstWorkoutToCurrentPeriod() throws {
        let workouts = [summary("2026-10-31T23:00:00Z"), summary("2026-11-05T10:00:00Z")]
        var page = try #require(PeriodTotals.page(workouts, period: .month, containing: now, now: now,
                                                  calendar: calendar()))
        #expect(page.interval.start == date("2026-11-01T00:00:00Z"))
        let previous = try #require(page.previous)
        page = try #require(PeriodTotals.page(workouts, period: .month, containing: previous, now: now,
                                              calendar: calendar()))
        #expect(page.interval.start == date("2026-10-01T00:00:00Z"))
        #expect(page.total.workouts == 1)
        #expect(page.previous == nil)
        let next = try #require(page.next)
        page = try #require(PeriodTotals.page(workouts, period: .month, containing: next, now: now,
                                              calendar: calendar()))
        #expect(page.interval.start == date("2026-11-01T00:00:00Z"))
        #expect(page.next == nil)
    }

    @Test func pageIsClampedToBounds() throws {
        let workouts = [summary("2024-06-01T10:00:00Z"), summary("2026-01-05T10:00:00Z")]
        let early = try #require(PeriodTotals.page(workouts, period: .year, containing: date("2000-01-01T00:00:00Z"),
                                                   now: now, calendar: calendar()))
        #expect(early.interval.start == date("2024-01-01T00:00:00Z"))
        #expect(early.total.workouts == 1)
        let late = try #require(PeriodTotals.page(workouts, period: .year, containing: date("2030-01-01T00:00:00Z"),
                                                  now: now, calendar: calendar()))
        #expect(late.interval.start == date("2026-01-01T00:00:00Z"))
        let middle = try #require(PeriodTotals.page(workouts, period: .year, containing: date("2025-03-01T00:00:00Z"),
                                                    now: now, calendar: calendar()))
        #expect(middle.total.workouts == 0)
        #expect(middle.previous != nil && middle.next != nil)
    }

    @Test func withoutWorkoutsOnlyTheCurrentPeriod() throws {
        let page = try #require(PeriodTotals.page([], period: .week, containing: now, now: now, calendar: calendar()))
        #expect(page.previous == nil)
        #expect(page.next == nil)
        #expect(page.total.workouts == 0)
        #expect(page.bars.allSatisfy { $0.workouts == 0 })
    }

    @Test func weekAcrossYearEdge() throws {
        // Monday 2026-12-28 … Sunday 2027-01-03.
        let newYear = date("2027-01-02T12:00:00Z")
        let page = try #require(PeriodTotals.page([summary("2026-12-31T10:00:00Z")], period: .week,
                                                  containing: newYear, now: newYear, calendar: calendar()))
        #expect(page.interval.start == date("2026-12-28T00:00:00Z"))
        #expect(page.bars.count == 7)
        #expect(page.bars[3].workouts == 1)
    }

    @Test func metricValues() {
        let total = PeriodTotal(interval: DateInterval(start: now, duration: 1), distanceMeters: 2500,
                                seconds: 5400, workouts: 3, calories: 120)
        #expect(total.value(.distance) == 2.5)
        #expect(total.value(.time) == 1.5)
        #expect(total.value(.workouts) == 3)
        #expect(total.value(.calories) == 120)
    }

    // MARK: Personal bests

    private func twoK(_ iso: String, seconds: Int, reached: Bool = true) -> WorkoutSummary {
        summary(iso, meters: 2000, seconds: seconds, target: .distance(meters: 2000), reached: reached)
    }

    private func key(_ target: SessionTarget, _ level: Int?) -> BestKey { BestKey(target: target, level: level) }

    @Test func qualificationAndProgression() {
        let a = twoK("2026-01-01T10:00:00Z", seconds: 500)
        let b = twoK("2026-02-01T10:00:00Z", seconds: 520)
        let c = twoK("2026-03-01T10:00:00Z", seconds: 480)
        let tie = twoK("2026-04-01T10:00:00Z", seconds: 480)
        let notReached = twoK("2026-05-01T10:00:00Z", seconds: 400, reached: false)
        let other = summary("2026-05-02T10:00:00Z", meters: 2000, seconds: 300, target: .distance(meters: 2500), reached: true)
        let bests = PersonalBests.compute([tie, notReached, b, other, c, a], levels: [:])
        #expect(bests.map(\.key) == [key(.distance(meters: 2000), nil), key(.distance(meters: 2500), nil)])
        #expect(bests[0].best.id == c.id)
        #expect(bests[0].progression.map(\.id) == [c.id, a.id])
    }

    @Test func levelsSeparateBestsAndProgressions() {
        let a = twoK("2026-01-01T10:00:00Z", seconds: 500)
        let b = twoK("2026-02-01T10:00:00Z", seconds: 480)
        let c = twoK("2026-03-01T10:00:00Z", seconds: 490)
        let d = twoK("2026-04-01T10:00:00Z", seconds: 470)
        let noLevel = twoK("2026-05-01T10:00:00Z", seconds: 600)
        let levels = [a.id: 10, b.id: 8, c.id: 10, d.id: 8]
        let bests = PersonalBests.compute([a, b, c, d, noLevel], levels: levels)
        #expect(bests.map(\.key.level) == [nil, 8, 10])
        #expect(bests[0].progression.map(\.id) == [noLevel.id])
        #expect(bests[1].progression.map(\.id) == [d.id, b.id])
        #expect(bests[2].progression.map(\.id) == [c.id, a.id])
    }

    @Test func customValuesAndCountTargets() {
        let cal1 = summary("2026-01-01T10:00:00Z", meters: 800, seconds: 300, target: .calories(75), reached: true)
        let cal2 = summary("2026-01-02T10:00:00Z", meters: 800, seconds: 290, target: .calories(75), reached: true)
        let strokes = summary("2026-01-03T10:00:00Z", meters: 800, seconds: 200, target: .strokes(120), reached: true)
        let odd = summary("2026-01-04T10:00:00Z", meters: 3333, seconds: 900, target: .distance(meters: 3333), reached: true)
        let time = summary("2026-01-05T10:00:00Z", meters: 1700, seconds: 420, target: .time(seconds: 420), reached: true)
        let interval = summary("2026-01-06T10:00:00Z", target: .intervals(IntervalWorkout.presets[0]), reached: true)
        let program = summary("2026-01-07T10:00:00Z", target: .program(ProgramRun(programID: 0, minutes: 15, peakLevel: 12)), reached: true)
        let manual = summary("2026-01-08T10:00:00Z", reached: false)
        let bests = PersonalBests.compute([cal1, cal2, strokes, odd, time, interval, program, manual], levels: [:])
        #expect(bests.map(\.key.target) == [.distance(meters: 3333), .time(seconds: 420), .calories(75), .strokes(120)])
        #expect(bests[2].best.id == cal2.id)
        #expect(bests[2].progression.map(\.id) == [cal2.id, cal1.id])
    }

    @Test func timeTargetUsesDistanceAndOrdering() {
        let t = summary("2026-01-01T10:00:00Z", meters: 7500, seconds: 1800, target: .time(seconds: 1800), reached: true)
        let t2 = summary("2026-01-08T10:00:00Z", meters: 7600, seconds: 1800, target: .time(seconds: 1800), reached: true)
        let t3 = summary("2026-01-10T10:00:00Z", meters: 1000, seconds: 240, target: .time(seconds: 240), reached: true)
        let d = summary("2026-01-09T10:00:00Z", meters: 500, seconds: 100, target: .distance(meters: 500), reached: true)
        let bests = PersonalBests.compute([t, t2, d, t3], levels: [t.id: 8, t2.id: 8, t3.id: 12])
        #expect(bests.map(\.key) == [key(.distance(meters: 500), nil), key(.time(seconds: 240), 12),
                                      key(.time(seconds: 1800), 8)])
        #expect(bests[2].best.id == t2.id)
        #expect(bests[2].progression.map(\.id) == [t2.id, t.id])
    }

    @Test func noBestsWithoutQualifying() {
        #expect(PersonalBests.compute([], levels: [:]).isEmpty)
        #expect(PersonalBests.compute([twoK("2026-01-01T10:00:00Z", seconds: 500, reached: false)], levels: [:]).isEmpty)
    }

    @Test func isNewBest() {
        let old = twoK("2026-01-01T10:00:00Z", seconds: 500)
        func new(_ s: WorkoutSummary, among: [WorkoutSummary], level: Int? = nil, levels: [UUID: Int] = [:]) -> Bool {
            PersonalBests.isNewBest(s, level: level, among: among, levels: levels)
        }
        #expect(new(twoK("2026-02-01T10:00:00Z", seconds: 499), among: [old]))
        #expect(!new(twoK("2026-02-01T10:00:00Z", seconds: 500), among: [old]))
        #expect(!new(twoK("2026-02-01T10:00:00Z", seconds: 501), among: [old]))
        #expect(new(twoK("2026-02-01T10:00:00Z", seconds: 900), among: []))
        #expect(!new(twoK("2026-02-01T10:00:00Z", seconds: 400, reached: false), among: []))
        let intervals = summary("2026-02-01T10:00:00Z", target: .intervals(IntervalWorkout.presets[0]), reached: true)
        #expect(!new(intervals, among: []))
        // The saved list may already contain the ended workout itself.
        let fresh = twoK("2026-02-01T10:00:00Z", seconds: 450)
        #expect(new(fresh, among: [old, fresh]))
    }

    @Test func isNewBestPerLevel() {
        let old = twoK("2026-01-01T10:00:00Z", seconds: 500)
        let slower = twoK("2026-02-01T10:00:00Z", seconds: 520)
        // The old best is level 10: on level 8 the slower workout is the first one there.
        #expect(PersonalBests.isNewBest(slower, level: 8, among: [old], levels: [old.id: 10]))
        #expect(!PersonalBests.isNewBest(slower, level: 10, among: [old], levels: [old.id: 10]))
        #expect(PersonalBests.isNewBest(slower, level: nil, among: [old], levels: [old.id: 10]))
        #expect(!PersonalBests.isNewBest(slower, level: nil, among: [old], levels: [:]))
    }

    @Test func isNewBestForTimeAndCountTargets() {
        let old = summary("2026-01-01T10:00:00Z", meters: 7500, target: .time(seconds: 1800), reached: true)
        let better = summary("2026-02-01T10:00:00Z", meters: 7501, target: .time(seconds: 1800), reached: true)
        let tie = summary("2026-02-01T10:00:00Z", meters: 7500, target: .time(seconds: 1800), reached: true)
        #expect(PersonalBests.isNewBest(better, level: nil, among: [old], levels: [:]))
        #expect(!PersonalBests.isNewBest(tie, level: nil, among: [old], levels: [:]))
        let calOld = summary("2026-01-01T10:00:00Z", seconds: 300, target: .calories(50), reached: true)
        let calNew = summary("2026-02-01T10:00:00Z", seconds: 299, target: .calories(50), reached: true)
        #expect(PersonalBests.isNewBest(calNew, level: nil, among: [calOld], levels: [:]))
    }

    // MARK: Levels

    private func levelSamples(_ levels: [Int?]) -> [WorkoutSample] {
        levels.enumerated().map { WorkoutSample(t: $0.offset + 1, distance: 0, strokes: 0, calories: 0, level: $0.element) }
    }

    @Test func dominantLevel() {
        #expect(WorkoutLevel.dominant([]) == nil)
        #expect(WorkoutLevel.dominant(levelSamples([nil, nil])) == nil)
        #expect(WorkoutLevel.dominant(levelSamples([8, 10, 10, 8, 10])) == 10)
        // Tie: the higher level; samples without a level do not count.
        #expect(WorkoutLevel.dominant(levelSamples([8, 8, 12, 12, nil, nil, nil])) == 12)
        #expect(WorkoutLevel.dominant(levelSamples([nil, 5])) == 5)
    }

    @Test func raceLevelSchedule() throws {
        #expect(RaceLevelSchedule(reference: []) == nil)
        #expect(RaceLevelSchedule(reference: levelSamples([nil, nil])) == nil)
        let samples = [WorkoutSample(t: 20, distance: 0, strokes: 0, calories: 0, level: 12),
                       WorkoutSample(t: 5, distance: 0, strokes: 0, calories: 0, level: 8),
                       WorkoutSample(t: 10, distance: 0, strokes: 0, calories: 0, level: nil),
                       WorkoutSample(t: 30, distance: 0, strokes: 0, calories: 0, level: 9)]
        let schedule = try #require(RaceLevelSchedule(reference: samples))
        #expect(schedule.level(atSecond: 0) == 8)
        #expect(schedule.level(atSecond: 4) == 8)
        #expect(schedule.level(atSecond: 5) == 8)
        #expect(schedule.level(atSecond: 19) == 8)
        #expect(schedule.level(atSecond: 20) == 12)
        #expect(schedule.level(atSecond: 29) == 12)
        #expect(schedule.level(atSecond: 30) == 9)
        #expect(schedule.level(atSecond: 500) == 9)
        #expect(schedule == RaceLevelSchedule(reference: samples))
    }

    // MARK: Weekly goal

    @Test func historySetTwiceInOneWeekReplaces() {
        let cal = calendar()
        var history = WeeklyGoalHistory()
        history.set(.distance(km: 20), now: now, calendar: cal)
        history.set(.workouts(3), now: date("2026-11-29T10:00:00Z"), calendar: cal)
        #expect(history.entries.count == 1)
        #expect(history.current(now: now, calendar: cal) == .workouts(3))
    }

    @Test func laterWeeksInheritAndEarlierAreNil() {
        let cal = calendar()
        var history = WeeklyGoalHistory()
        history.set(.distance(km: 20), now: now, calendar: cal)
        #expect(history.goal(forWeekContaining: date("2026-12-20T10:00:00Z"), calendar: cal) == .distance(km: 20))
        #expect(history.goal(forWeekContaining: date("2026-11-22T10:00:00Z"), calendar: cal) == nil)
        history.set(nil, now: date("2026-12-07T10:00:00Z"), calendar: cal)
        #expect(history.goal(forWeekContaining: date("2026-12-14T10:00:00Z"), calendar: cal) == nil)
        #expect(history.goal(forWeekContaining: date("2026-12-01T10:00:00Z"), calendar: cal) == .distance(km: 20))
    }

    @Test func historyCodableRoundTrip() throws {
        var history = WeeklyGoalHistory()
        history.set(.time(minutes: 120), now: now, calendar: calendar())
        let data = try JSONEncoder().encode(history)
        #expect(try JSONDecoder().decode(WeeklyGoalHistory.self, from: data) == history)
    }

    @Test func progressPerGoalType() {
        let cal = calendar()
        let items = [summary("2026-11-24T10:00:00Z", meters: 12400, seconds: 3000),
                     summary("2026-11-17T10:00:00Z", meters: 5000)]
        let km = WeeklyProgress.of(.distance(km: 20), summaries: items, week: now, calendar: cal)
        #expect(km.value == 12.4 && km.goal == 20 && !km.met)
        let minutes = WeeklyProgress.of(.time(minutes: 50), summaries: items, week: now, calendar: cal)
        #expect(minutes.value == 50 && minutes.met)
        let count = WeeklyProgress.of(.workouts(2), summaries: items, week: now, calendar: cal)
        #expect(count.value == 1 && !count.met)
    }

    private func streak(_ items: [WorkoutSummary], _ entries: [(String, WeeklyGoal?)], now: Date? = nil) -> (current: Int, longest: Int) {
        let cal = calendar()
        var history = WeeklyGoalHistory()
        for (iso, goal) in entries { history.set(goal, now: date(iso), calendar: cal) }
        return WeeklyStreak.compute(summaries: items, history: history, now: now ?? self.now, calendar: cal)
    }

    // Weeks (Monday): W1 11-02, W2 11-09, W3 11-16, W4 11-23 (current).
    @Test func currentWeekUnmetDoesNotBreak() {
        let items = [summary("2026-11-03T10:00:00Z"), summary("2026-11-10T10:00:00Z"), summary("2026-11-17T10:00:00Z")]
        let result = streak(items, [("2026-11-03T10:00:00Z", .workouts(1))])
        #expect(result.current == 3 && result.longest == 3)
    }

    @Test func currentWeekMetCounts() {
        let items = [summary("2026-11-10T10:00:00Z"), summary("2026-11-17T10:00:00Z"), summary("2026-11-24T10:00:00Z")]
        let result = streak(items, [("2026-11-03T10:00:00Z", .workouts(1))])
        // W1 unmet breaks (0), W2, W3, W4 met.
        #expect(result.current == 3 && result.longest == 3)
    }

    @Test func unmetPastWeekBreaksAndLongestKept() {
        let items = [summary("2026-11-03T10:00:00Z"), summary("2026-11-10T10:00:00Z"), summary("2026-11-24T10:00:00Z")]
        let result = streak(items, [("2026-11-03T10:00:00Z", .workouts(1))])
        #expect(result.current == 1 && result.longest == 2)
    }

    @Test func weekWithOffBreaksStreak() {
        let items = [summary("2026-11-03T10:00:00Z"), summary("2026-11-10T10:00:00Z"), summary("2026-11-17T10:00:00Z")]
        let result = streak(items, [("2026-11-03T10:00:00Z", .workouts(1)), ("2026-11-10T10:00:00Z", nil),
                                    ("2026-11-17T10:00:00Z", .workouts(1))])
        #expect(result.current == 1 && result.longest == 1)
    }

    @Test func noHistoryNoStreak() {
        let result = streak([summary("2026-11-24T10:00:00Z")], [])
        #expect(result.current == 0 && result.longest == 0)
    }

    @Test func goalAppliesThatWeekOnly() {
        // 10 km goal until W2, then 100 km: W1 (12 km) met under the old goal, W2 (12 km) not under the new.
        let items = [summary("2026-11-03T10:00:00Z", meters: 12000), summary("2026-11-10T10:00:00Z", meters: 12000)]
        let result = streak(items, [("2026-11-03T10:00:00Z", .distance(km: 10)), ("2026-11-10T10:00:00Z", .distance(km: 100))],
                            now: date("2026-11-12T10:00:00Z"))
        #expect(result.current == 1 && result.longest == 1)
    }
}
