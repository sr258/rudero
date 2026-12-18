import RowerKit
import SwiftUI

/// Statistics tab: period totals and personal bests of the current list (UC-19). The page and
/// bests are built on data or navigation changes, not per render (NFR-04).
struct StatisticsScreen: View {
    let summaries: [WorkoutSummary]
    /// Dominant level per workout id; `nil` until it matches `summaries` (Decision 4): the bests
    /// are only built from a complete map, so rows never jump from no level to a level.
    var levels: [UUID: Int]?
    var examples: [DemoWorkoutGenerator.Workout] = []
    var canRowAgain = false
    var onRowAgain: (SessionTarget?) -> Void = { _ in }
    var onRace: (WorkoutSummary, [WorkoutSample]) -> Void = { _, _ in }
    /// The saved workouts are still being fetched.
    var isLoading = false
    @Environment(DeviceManager.self) private var deviceManager
    @Environment(\.calorieSource) private var calorieSource
    /// `@AppStorage` keys of the remembered choices (standard domain: "Delete all data" wipes them).
    static let periodKey = "statistics.period"
    static let metricKey = "statistics.metric"
    @AppStorage(StatisticsScreen.periodKey) private var period = StatsPeriod.week
    @AppStorage(StatisticsScreen.metricKey) private var metric = StatsMetric.distance
    /// A date inside the shown period; `nil` is the current one (not remembered, UC-19 AC1).
    @State private var shown: Date?
    @State private var page: PeriodPage?
    @State private var bests: [PersonalBest] = []
    /// The bests were built once from a complete level map.
    @State private var bestsBuilt = false
    @State private var bestsTask: Task<Void, Never>?
    @State private var pageTask: Task<Void, Never>?

    var body: some View {
        let isDemo = deviceManager.isDemo
        StatisticsView(page: page, bests: bests, hasWorkouts: !summaries.isEmpty, period: $period,
                       metric: $metric, onShow: { shown = $0 }, isLoading: isLoading || !bestsBuilt)
            .navigationDestination(for: BestKey.self) { key in
                if let best = bests.first(where: { $0.key == key }) {
                    PersonalBestProgressionView(best: best)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let summary = summaries.first(where: { $0.id == id }) {
                    WorkoutDetailScreen(
                        summary: summary, demoSamples: isDemo ? examples.first { $0.summary.id == id }?.samples : nil,
                        demoCooldownSamples: isDemo ? examples.first { $0.summary.id == id }?.cooldownSamples ?? [] : [],
                        canRowAgain: canRowAgain
                            && !HistoryScreen.isProgramOnManual(summary.target, kind: deviceManager.device.effectiveInfo.kind),
                        onRowAgain: onRowAgain, onRace: onRace)
                }
            }
            .onChange(of: summaries, initial: true) {
                rebuildBests()
                rebuildPage()
            }
            .onChange(of: levels) { rebuildBests() }
            .onChange(of: calorieSource) { rebuildPage() }
            .onChange(of: period) {
                // Another period type opens at its current period.
                shown = nil
                rebuildPage()
            }
            .onChange(of: shown) { rebuildPage() }
    }

    /// Bests and the page are computed off the main actor (NFR-24); a newer build cancels an older one.
    private func rebuildBests() {
        // Without a complete level map the old bests stay (or the loading state) until it arrives.
        guard let levels else { return }
        let summaries = summaries
        bestsTask?.cancel()
        bestsTask = Task {
            let computed = await Task.detached(priority: .userInitiated) {
                PersonalBests.compute(summaries, levels: levels)
            }.value
            guard !Task.isCancelled else { return }
            bests = computed
            bestsBuilt = true
        }
    }

    private func rebuildPage() {
        let summaries = summaries, period = period, shown = shown, source = calorieSource
        pageTask?.cancel()
        pageTask = Task {
            let computed = await Task.detached(priority: .userInitiated) {
                let now = Date()
                return PeriodTotals.page(summaries, period: period, containing: shown ?? now, now: now,
                                         calendar: .current, source: source)
            }.value
            guard !Task.isCancelled else { return }
            page = computed
        }
    }
}
