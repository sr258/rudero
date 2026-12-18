import RowerKit
import SwiftUI

/// Loads the samples of a saved workout (or takes the demo example's) and wires Delete and
/// Row again.
struct WorkoutDetailScreen: View {
    let summary: WorkoutSummary
    /// Samples of a demo example; `nil` loads them from the store.
    var demoSamples: [WorkoutSample]?
    /// Cooldown samples of a demo example (empty without a cooldown).
    var demoCooldownSamples: [WorkoutSample] = []
    var canRowAgain = false
    var onRowAgain: (SessionTarget?) -> Void = { _ in }
    /// Races the workout with its loaded samples (Decision 21).
    var onRace: (WorkoutSummary, [WorkoutSample]) -> Void = { _, _ in }
    @Environment(WorkoutStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthSync.self) private var health: HealthSync?
    /// `@AppStorage` key of the chart axis.
    static let axisKey = "history.chartAxis"
    @AppStorage(WorkoutDetailScreen.axisKey) private var axis = ChartAxis.time
    private let stored = StoredProfile()
    @State private var samples: [WorkoutSample] = []
    @State private var cooldownSamples: [WorkoutSample] = []
    @State private var isLoading = true

    var body: some View {
        WorkoutDetailView(
            summary: summary, samples: demoSamples ?? samples, cooldownSamples: demoSamples == nil ? cooldownSamples : demoCooldownSamples, isLoading: demoSamples == nil && isLoading,
            canRowAgain: canRowAgain, isDemo: demoSamples != nil,
            zones: stored.profile.zones(in: CurrentYear.value), axis: $axis,
            onRowAgain: { onRowAgain(summary.target) },
            showsRace: HistoryRules.showsRace(summary), onRace: { onRace(summary, demoSamples ?? samples) },
            onDelete: {
                let id = summary.id
                Task { await store.delete(id: id) }
                dismiss()
            }, deletesFromHealth: health?.deletesFromHealth ?? false)
            .task(id: summary.id) {
                guard demoSamples == nil else { return }
                isLoading = true
                let data = await store.samplesData(id: summary.id)
                // Decoding 7,200 samples must not block scrolling.
                samples = await Task.detached {
                    data.flatMap { try? WorkoutSampleCodec.decode($0) } ?? []
                }.value
                if summary.cooldown != nil, let cooldownData = await store.cooldownSamplesData(id: summary.id) {
                    cooldownSamples = await Task.detached {
                        (try? WorkoutSampleCodec.decode(cooldownData)) ?? []
                    }.value
                }
                isLoading = false
            }
    }
}
