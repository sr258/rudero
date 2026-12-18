import RowerKit
import SwiftUI

/// History tab: shows the current list of `RootView` (saved workouts, or the demo examples while
/// demo mode is on, UC-17 AC5).
struct HistoryScreen: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(DeviceManager.self) private var deviceManager
    @Environment(HealthSync.self) private var health: HealthSync?
    /// `@AppStorage` key of the type filter.
    static let filterKey = "history.filter"
    @AppStorage(HistoryScreen.filterKey) private var filter = WorkoutType.all
    var canRowAgain = false
    var onRowAgain: (SessionTarget?) -> Void = { _ in }
    var onRace: (WorkoutSummary, [WorkoutSample]) -> Void = { _, _ in }
    /// The current list (`RootView.currentList`); the filter applies in memory.
    var summaries: [WorkoutSummary] = []
    /// The demo examples with their samples, for the detail while demo mode is on.
    var examples: [DemoWorkoutGenerator.Workout] = []
    /// The saved workouts are still being fetched.
    var isLoading = false
    /// Week sections for the current data and filter; rebuilt off the main actor on change, not
    /// per render (NFR-04, NFR-24). `nil` until the first build finished.
    @State private var sections: [HistorySection]?
    @State private var buildTask: Task<Void, Never>?

    var body: some View {
        let isDemo = deviceManager.isDemo
        HistoryListView(sections: sections ?? [], filter: $filter, isDemo: isDemo,
                        onDelete: { id in Task { await store.delete(id: id) } }, deletesFromHealth: health?.deletesFromHealth ?? false,
                        isLoading: isLoading || sections == nil)
            .navigationDestination(for: UUID.self) { id in
                if let summary = summaries.first(where: { $0.id == id }) {
                    WorkoutDetailScreen(
                        summary: summary, demoSamples: isDemo ? examples.first { $0.summary.id == id }?.samples : nil,
                        demoCooldownSamples: isDemo ? examples.first { $0.summary.id == id }?.cooldownSamples ?? [] : [],
                        canRowAgain: canRowAgain
                            && !Self.isProgramOnManual(summary.target, kind: deviceManager.device.effectiveInfo.kind), onRowAgain: onRowAgain, onRace: onRace)
                }
            }
            // Until the first build finished, a progress view shows instead of the empty state.
            .onChange(of: summaries, initial: true) { rebuildSections() }
            .onChange(of: filter) {
                // The list of the previous filter must not stay tappable while the new one builds.
                sections = nil
                rebuildSections()
            }
    }

    /// Resistance programs need adjustable resistance (UC-11 AC5).
    static func isProgramOnManual(_ target: SessionTarget?, kind: RowerKind) -> Bool {
        if case .program = target, kind == .manual { return true }
        return false
    }

    private func rebuildSections() {
        let summaries = summaries, filter = filter
        buildTask?.cancel()
        buildTask = Task {
            let built = await Task.detached(priority: .userInitiated) {
                HistorySection.group(summaries, type: filter)
            }.value
            guard !Task.isCancelled else { return }
            sections = built
        }
    }
}
