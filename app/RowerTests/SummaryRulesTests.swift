import Foundation
import Testing
import RowerKit
@testable import Rower

/// Summary and live rules that UI tests used to cover (S06a): zones, level chart, program profile.
@MainActor
struct SummaryRulesTests {
    private func sample(_ t: Int, hr: Int? = nil, level: Int? = nil) -> WorkoutSample {
        WorkoutSample(t: t, distance: t * 4, strokes: t / 3, calories: t, spm: 22, hr: hr, level: level, pace: 120)
    }

    @Test func liveZoneComesFromTheProfile() {
        let profile = Profile(maxHROverride: 190)
        // 50 to 60 % of HRmax is zone 1.
        #expect(LiveScreen.heartRateZone(heartRate: 105, profile: profile, year: 2026) == 1)
        #expect(LiveScreen.heartRateZone(heartRate: 185, profile: profile, year: 2026) == 5)
        #expect(LiveScreen.heartRateZone(heartRate: nil, profile: profile, year: 2026) == nil)
    }

    @Test func noProfileMeansNoZones() {
        #expect(Profile().zones(in: 2026) == nil)
        #expect(LiveScreen.heartRateZone(heartRate: 140, profile: Profile(), year: 2026) == nil)
        let samples = (0..<20).map { sample($0, hr: 140) }
        #expect(HeartRateZonesSection.secondsToShow(samples: samples, zones: nil) == nil)
    }

    @Test func zonesSectionNeedsZonesAndHeartRateSamples() throws {
        let zones = HeartRateZones(maxHR: 190)
        let withHR = (0..<20).map { sample($0, hr: 140) }
        let seconds = try #require(HeartRateZonesSection.secondsToShow(samples: withHR, zones: zones))
        #expect(seconds.count == 6)
        #expect(seconds.contains { $0 > 0 })
        let withoutHR = (0..<20).map { sample($0) }
        #expect(HeartRateZonesSection.secondsToShow(samples: withoutHR, zones: zones) == nil)
        #expect(HeartRateZonesSection.secondsToShow(samples: [], zones: zones) == nil)
    }

    @Test func levelChartIsShownForPlainIntervalAndProgramWorkouts() {
        let examples = DemoWorkoutGenerator.examples(now: Date())
        for type in [WorkoutType.justRow, .intervals, .program] {
            let example = examples.first { WorkoutType.of($0.summary.target) == type && !$0.samples.isEmpty }
            #expect(example != nil, "\(type)")
            guard let example else { continue }
            #expect(DetailChart.visible(samples: example.samples).contains(.level), "\(type)")
        }
    }

    @Test func programProfileIsShownOnlyForProgramsWithSamples() throws {
        let examples = DemoWorkoutGenerator.examples(now: Date())
        let program = try #require(examples.first { WorkoutType.of($0.summary.target) == .program })
        #expect(SummaryView.showsProgramProfile(target: program.summary.target, samples: program.samples))
        #expect(!SummaryView.showsProgramProfile(target: program.summary.target, samples: []))
        let plain = try #require(examples.first { WorkoutType.of($0.summary.target) == .justRow })
        #expect(!SummaryView.showsProgramProfile(target: plain.summary.target, samples: plain.samples))
        let unknown = SessionTarget.program(ProgramRun(programID: 99, minutes: 15, peakLevel: 12))
        #expect(!SummaryView.showsProgramProfile(target: unknown, samples: program.samples))
    }

    // MARK: Ghost result and new personal best (S09 T6)

    private let en = Locale(identifier: "en_US")

    @Test func ghostTextCoversAllCases() {
        #expect(SummaryRules.ghostText(.beaten(by: .seconds(4.3)), locale: en) == "Beaten by 4.3 s")
        #expect(SummaryRules.ghostText(.behind(by: .seconds(12)), locale: en) == "Ahead by 12.0 s")
        #expect(SummaryRules.ghostText(.beaten(by: .meters(1_250)), locale: en) == "Beaten by 1,250 m")
        #expect(SummaryRules.ghostText(.behind(by: .meters(8)), locale: en) == "Ahead by 8 m")
        #expect(SummaryRules.ghostText(.level, locale: en) == "Level")
        #expect(SummaryRules.ghostText(.notFinished, locale: en) == "Not finished")
    }

    private func twoK(_ seconds: Int, reached: Bool = true, daysAgo: Int = 0) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(), startDate: Date(timeIntervalSince1970: 1_700_000_000 - Double(daysAgo) * 86_400),
            target: .distance(meters: 2_000), targetReached: reached, elapsed: .seconds(seconds),
            distanceMeters: 2_000, strokes: 200, calories: 100, averagePace: .seconds(seconds / 4),
            averageSPM: 24, maxSPM: 30, averageHR: nil, maxHR: nil)
    }

    @Test func twoColumnsOnWideOrWideAndShortScreens() {
        // iPhone landscape.
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 667, height: 375)))
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 874, height: 402)))
        // iPad landscape and portrait, Mac window.
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 1_180, height: 800)))
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 820, height: 1_160)))
        // iPhone portrait, narrow split view, 320 pt.
        #expect(!SummaryView.usesTwoColumns(for: CGSize(width: 402, height: 874)))
        #expect(!SummaryView.usesTwoColumns(for: CGSize(width: 600, height: 900)))
        #expect(!SummaryView.usesTwoColumns(for: CGSize(width: 320, height: 400)))
    }

    @Test func largeFiguresAndWiderRailOnlyWithHeight() {
        #expect(!SummaryView.usesLargeFigures(for: CGSize(width: 874, height: 402)))
        #expect(SummaryView.railWidth(for: CGSize(width: 874, height: 402)) == 230)
        #expect(SummaryView.usesLargeFigures(for: CGSize(width: 1_180, height: 800)))
        #expect(SummaryView.railWidth(for: CGSize(width: 1_180, height: 800)) == 320)
    }

    @Test func newBestDecisionAtTheHost() {
        let ended = twoK(480)
        // First workout of the category.
        #expect(SummaryRules.isNewPersonalBest(ended, among: []))
        // Better than the saved one, tie, worse.
        #expect(SummaryRules.isNewPersonalBest(ended, among: [twoK(500, daysAgo: 1)]))
        #expect(!SummaryRules.isNewPersonalBest(ended, among: [twoK(480, daysAgo: 1)]))
        #expect(!SummaryRules.isNewPersonalBest(ended, among: [twoK(470, daysAgo: 1)]))
        // The ended workout already in the list is ignored.
        #expect(SummaryRules.isNewPersonalBest(ended, among: [ended, twoK(500, daysAgo: 1)]))
        // Not reached, or a target that never counts (custom values do).
        #expect(!SummaryRules.isNewPersonalBest(twoK(480, reached: false), among: []))
        var odd = twoK(480)
        odd.target = .intervals(IntervalWorkout.presets[0])
        #expect(!SummaryRules.isNewPersonalBest(odd, among: []))
        odd.target = .distance(meters: 1_234)
        #expect(SummaryRules.isNewPersonalBest(odd, among: []))
    }

    @Test func newBestAgainstTheDemoExamples() throws {
        let examples = DemoWorkoutGenerator.examples(now: Date()).map(\.summary)
        var fast = twoK(1)
        fast.id = UUID()
        #expect(SummaryRules.isNewPersonalBest(fast, among: examples))
        var slow = twoK(100_000)
        slow.id = UUID()
        #expect(!SummaryRules.isNewPersonalBest(slow, among: examples + [twoK(480)]))
    }

    /// UC-19 AC4: the comparison is per level; a workout of another level or an unknown one never counts.
    @Test func newBestIsPerLevel() {
        let ended = twoK(480)
        var slowerOnTen = twoK(470, daysAgo: 1)
        slowerOnTen.id = UUID()
        var slowOnTwelve = twoK(600, daysAgo: 2)
        slowOnTwelve.id = UUID()
        let levels = [slowerOnTen.id: 10, slowOnTwelve.id: 12]
        let list = [slowerOnTen, slowOnTwelve]
        #expect(!SummaryRules.isNewPersonalBest(ended, level: 10, among: list, levels: levels))
        #expect(SummaryRules.isNewPersonalBest(ended, level: 12, among: list, levels: levels))
        #expect(SummaryRules.isNewPersonalBest(ended, level: 8, among: list, levels: levels))
        #expect(SummaryRules.isNewPersonalBest(ended, level: nil, among: list, levels: levels))
    }
}
