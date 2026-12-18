import Foundation
import Testing
import RowerKit
@testable import Rower

/// History and detail rules that UI tests used to cover (S06a): empty state, section choice,
/// charts shown, row-again availability, stored keys.
struct HistoryRulesTests {
    private func defaults() -> UserDefaults {
        let name = "HistoryRulesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func example(_ type: WorkoutType) -> DemoWorkoutGenerator.Workout? {
        DemoWorkoutGenerator.examples(now: Date()).first { WorkoutType.of($0.summary.target) == type }
    }

    @Test func emptyStateDependsOnTheFilter() {
        #expect(HistoryListView.emptyState(filter: .all) == .noWorkouts)
        for type in WorkoutType.allCases where type != .all {
            #expect(HistoryListView.emptyState(filter: type) == .noMatches)
        }
    }

    @Test func intervalWorkoutsShowThePhaseTableOthersTheSplits() throws {
        let interval = try #require(example(.intervals))
        #expect(WorkoutResultsTable.showsIntervalResults(target: interval.summary.target, samples: interval.samples))
        // Interval target without work-phase samples falls back to splits.
        #expect(!WorkoutResultsTable.showsIntervalResults(target: interval.summary.target, samples: []))
        let plain = try #require(example(.justRow))
        #expect(!WorkoutResultsTable.showsIntervalResults(target: plain.summary.target, samples: plain.samples))
        // Samples of an interval workout under another target: splits.
        #expect(!WorkoutResultsTable.showsIntervalResults(target: nil, samples: interval.samples))
    }

    @Test func chartsAreShownOnlyWithData() {
        func sample(_ t: Int, hr: Int? = nil, level: Int? = nil) -> WorkoutSample {
            WorkoutSample(t: t, distance: t * 4, strokes: t / 3, calories: t, spm: 22, hr: hr, level: level, pace: 120)
        }
        let manual = (0..<20).map { sample($0) }
        #expect(DetailChart.visible(samples: manual) == [.pace, .strokeRate])
        let withHR = (0..<20).map { sample($0, hr: 140) }
        #expect(DetailChart.visible(samples: withHR) == [.pace, .strokeRate, .heartRate])
        let motorised = (0..<20).map { sample($0, hr: 140, level: 8) }
        #expect(DetailChart.visible(samples: motorised) == DetailChart.allCases)
        #expect(DetailChart.visible(samples: []).isEmpty)
    }

    @Test func demoExamplesWithHeartRateAndLevelsShowAllCharts() throws {
        for example in DemoWorkoutGenerator.examples(now: Date()) where !example.samples.isEmpty {
            let visible = DetailChart.visible(samples: example.samples)
            #expect(visible.contains(.heartRate) == example.samples.contains { $0.hr != nil })
            #expect(visible.contains(.level) == example.samples.contains { $0.level != nil })
        }
        let program = try #require(example(.program))
        #expect(DetailChart.visible(samples: program.samples).contains(.level))
    }

    @Test func programOnManualRowerCannotRowAgain() {
        let run = ProgramRun(programID: 0, minutes: 15, peakLevel: 12)
        #expect(HistoryScreen.isProgramOnManual(.program(run), kind: .manual))
        #expect(!HistoryScreen.isProgramOnManual(.program(run), kind: .motorised))
        #expect(!HistoryScreen.isProgramOnManual(.time(seconds: 600), kind: .manual))
        #expect(!HistoryScreen.isProgramOnManual(nil, kind: .manual))
    }

    /// Row again is offered only while a rower is connected.
    @Test func rowAgainNeedsAConnectedRower() {
        #expect(RootView.canRow(connection: .connected(name: "Rower")))
        #expect(!RootView.canRow(connection: .searching))
    }

    /// Weaker than a relaunch check: it pins the keys and the raw-value round trip, not the
    /// write by SwiftUI's `@AppStorage`.
    @Test func storedFilterAndAxisRoundTripThroughTheirKeys() {
        #expect(HistoryScreen.filterKey == "history.filter")
        #expect(WorkoutDetailScreen.axisKey == "history.chartAxis")
        let store = defaults()
        for type in WorkoutType.allCases {
            store.set(type.rawValue, forKey: HistoryScreen.filterKey)
            #expect(store.string(forKey: HistoryScreen.filterKey).flatMap(WorkoutType.init(rawValue:)) == type)
        }
        for axis in ChartAxis.allCases {
            store.set(axis.rawValue, forKey: WorkoutDetailScreen.axisKey)
            #expect(store.string(forKey: WorkoutDetailScreen.axisKey).flatMap(ChartAxis.init(rawValue:)) == axis)
        }
    }

    /// S06b T5: every chart gets distinct whole-number ticks inside its y domain.
    @Test @MainActor func chartYAxisTicksLieInsideTheDomainAndNeverRepeat() {
        func runs(_ values: [Double]) -> [[ChartSeries.Point]] {
            let samples = values.enumerated().map {
                WorkoutSample(t: $0.offset, distance: $0.offset, strokes: 0, calories: 0, spm: nil, hr: nil,
                              level: nil, pace: $0.element)
            }
            return ChartSeries.runs(samples, value: \.pace)
        }
        let cases: [([[ChartSeries.Point]], HeartRateZones?)] = [
            (runs([156.2, 156.8, 156.5]), nil),        // flat pace: widened to the tick pair
            (runs([156.2, 157.4]), nil),
            (runs([140]), nil),                         // single sample
            (runs([7, 7, 7]), nil),                     // constant level
            (runs([18, 31, 24]), nil),
            (runs([120, 150]) + runs([135, 180]), nil), // pace gap: two runs
            (runs([95, 160, 172]), HeartRateZones(maxHR: 190)),
        ]
        for (series, zones) in cases {
            let (domain, ticks) = WorkoutChartsView.yAxis(runs: series, zones: zones)
            let values = series.flatMap { $0.map(\.value) }
            #expect(ticks.count >= 2)
            #expect(Set(ticks.map { Int($0.rounded()) }).count == ticks.count)
            #expect(ticks.allSatisfy { domain.contains($0) && $0 == $0.rounded() })
            #expect(values.allSatisfy { domain.contains($0) })
        }
        #expect(WorkoutChartsView.yAxis(runs: runs([156.2, 156.8]), zones: nil) == (156...157, [156, 157]))
        #expect(WorkoutChartsView.yAxis(runs: runs([140]), zones: nil) == (138...142, [138, 140, 142]))
    }

    @Test @MainActor func developerRouteIsAbsentWithoutLaunchArgument() {
        #expect(LaunchOptions.developerRoute == nil)
    }

    @Test func developerRouteParsesGalleryAndBackup() {
        #expect(LaunchOptions.developerRoute("gallery") == .gallery)
        #expect(LaunchOptions.developerRoute("backup") == .backup)
        #expect(LaunchOptions.developerRoute("other") == nil)
        #expect(LaunchOptions.developerRoute(nil) == nil)
    }

    @Test func deleteMessageNamesHealthOnlyWhenItIsDeleted() {
        #expect(HistoryRules.deleteMessage(deletesFromHealth: true) == "It is also removed from Apple Health.")
        #expect(HistoryRules.deleteMessage(deletesFromHealth: false).isEmpty)
    }

    @Test func raceThisWorkoutVisibilityAndEnabling() throws {
        let reached = try #require(DemoWorkoutGenerator.examples(now: Date()).map(\.summary)
            .first { !GhostReferences.candidates([$0]).isEmpty })
        #expect(HistoryRules.showsRace(reached))
        #expect(HistoryRules.canRace(reached, canRowAgain: true, samplesLoaded: true))
        #expect(!HistoryRules.canRace(reached, canRowAgain: false, samplesLoaded: true))
        #expect(!HistoryRules.canRace(reached, canRowAgain: true, samplesLoaded: false))
        var notReached = reached
        notReached.targetReached = false
        #expect(!HistoryRules.showsRace(notReached))
        var justRow = reached
        justRow.target = nil
        #expect(!HistoryRules.showsRace(justRow))
    }
}
