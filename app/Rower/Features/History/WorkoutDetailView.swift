import RowerKit
import SwiftUI

/// One saved workout: values, charts and splits (UC-18). Takes values only; `WorkoutDetailScreen`
/// loads them.
struct WorkoutDetailView: View {
    let summary: WorkoutSummary
    let samples: [WorkoutSample]
    /// Samples of the cooldown (`summary.cooldown`): level range and heart rate of its section.
    var cooldownSamples: [WorkoutSample] = []
    /// Samples are still being decoded.
    var isLoading = false
    var canRowAgain = false
    /// Demo example workouts cannot be deleted.
    var isDemo = false
    /// Zones of the current profile; `nil` hides time in zones and the chart bands.
    var zones: HeartRateZones?
    @Binding var axis: ChartAxis
    var onRowAgain: () -> Void = {}
    /// "Race this workout" is offered (the workout qualifies as a ghost); `canRowAgain` and loaded
    /// samples enable it (`HistoryRules.canRace`).
    var showsRace = false
    var onRace: () -> Void = {}
    var onDelete: () -> Void = {}
    /// The delete also removes the workout from Apple Health: adds a note to the confirmation.
    var deletesFromHealth = false
    /// Opens the delete confirmation on appear (state gallery).
    var showsDeleteConfirmation = false
    @State private var confirmDelete = false
    @State private var exportFailed = false
    #if os(iOS)
    @State private var exportedFile: ExportedFile?
    #else
    @State private var exportDocument: ExportDocument?
    @State private var exportFormat = ExportFormat.csv
    @State private var exportFileName = ""
    @State private var showsExporter = false
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.startDate, format: .dateTime.year().month().day().hour().minute())
                        .foregroundStyle(.secondary)
                    if summary.targetReached {
                        Label("Target reached", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.headline)
                    }
                    if isDemo {
                        Text("Demo")
                            .font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(.tint.opacity(0.2), in: Capsule())
                    }
                }
                WorkoutValuesGrid(summary: summary)
                CalorieNote(summary: summary)
                if let cooldown = summary.cooldown {
                    CooldownSection(cooldown: cooldown, samples: cooldownSamples)
                }
                if !isLoading { HeartRateZonesSection(samples: samples, zones: zones) }
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                        .accessibilityIdentifier("detail.loading")
                } else if samples.isEmpty {
                    Text("No chart data for this workout")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("detail.noSamples")
                } else {
                    if case .program(let run) = summary.target {
                        ProgramProfileSection(run: run, elapsed: summary.elapsed, samples: samples)
                    }
                    Picker("Chart axis", selection: $axis) {
                        Text("Time").tag(ChartAxis.time)
                        Text("Distance").tag(ChartAxis.distance)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("detail.axis")
                    WorkoutChartsView(samples: samples, axis: axis, zones: zones)
                    WorkoutResultsTable(target: summary.target, samples: samples)
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(IntervalFormat.typeLabel(summary.target))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup {
                Button("Row again", action: onRowAgain)
                    .disabled(!canRowAgain)
                    .accessibilityIdentifier("detail.rowAgain")
                if showsRace {
                    Button("Race this workout", action: onRace)
                        .disabled(!HistoryRules.canRace(summary, canRowAgain: canRowAgain, samplesLoaded: !isLoading))
                        .accessibilityIdentifier("detail.race")
                }
                if !isDemo {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("detail.delete")
                }
            }
            ToolbarItem {
                Menu {
                    Button("CSV (Spreadsheet)") { export(.csv) }
                        .accessibilityIdentifier("detail.export.csv")
                    Button("TCX (Training platforms)") { export(.tcx) }
                        .accessibilityIdentifier("detail.export.tcx")
                    Button("FIT (Garmin, Strava)") { export(.fit) }
                        .accessibilityIdentifier("detail.export.fit")
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(isLoading)
                .accessibilityIdentifier("detail.export")
            }
        }
        .alert("Delete workout?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            let text = HistoryRules.deleteMessage(deletesFromHealth: deletesFromHealth)
            if !text.isEmpty { Text(verbatim: text) }
        }
        .onAppear { if showsDeleteConfirmation { confirmDelete = true } }
        .alert("Export failed", isPresented: $exportFailed) {
            Button("OK") {}
        } message: {
            Text("The file could not be created.")
        }
        #if os(iOS)
        .sheet(item: $exportedFile) { file in
            ActivityView(url: file.url) { exportedFile = nil }
                .ignoresSafeArea()
        }
        #else
        .fileExporter(isPresented: $showsExporter, document: exportDocument,
                      contentType: WorkoutExport.contentType(exportFormat),
                      defaultFilename: exportFileName) { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                exportFailed = true
            }
        }
        #endif
    }

    /// Encodes off the main actor (a 2-hour workout has 7,200 samples), then presents the share
    /// sheet (iOS/iPadOS) or the save dialog (macOS).
    private func export(_ format: ExportFormat) {
        let summary = summary, samples = samples, cooldownSamples = cooldownSamples
        let source = CalorieSettings.effectiveSource(defaults: .standard, year: CurrentYear.value)
        Task {
            #if os(iOS)
            do {
                let url = try await Task.detached {
                    try WorkoutExport.write(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                            source: source, format: format)
                }.value
                exportedFile = ExportedFile(url: url)
            } catch {
                exportFailed = true
            }
            #else
            let data = await Task.detached { format.data(summary: summary, samples: samples, cooldownSamples: cooldownSamples, source: source) }.value
            // The content type adds the extension; with it the name would end in `.csv.csv`.
            exportFileName = (WorkoutExport.fileName(summary: summary, format: format) as NSString)
                .deletingPathExtension
            exportFormat = format
            exportDocument = ExportDocument(data: data)
            showsExporter = true
            #endif
        }
    }
}

#if DEBUG
#Preview("Typical") {
    let w = Fixtures.detail()
    NavigationStack {
        WorkoutDetailView(summary: w.summary, samples: w.samples, canRowAgain: true, axis: .constant(.time))
    }
}
#Preview("Race this workout") {
    let w = Fixtures.raceDetail()
    NavigationStack {
        WorkoutDetailView(summary: w.summary, samples: w.samples, canRowAgain: true, axis: .constant(.time), showsRace: true)
    }
}
#Preview("Zone bands") {
    let w = Fixtures.detail()
    NavigationStack { WorkoutDetailView(summary: w.summary, samples: w.samples, zones: Fixtures.zones, axis: .constant(.time)) }
}
#Preview("Distance axis") {
    let w = Fixtures.detail()
    NavigationStack { WorkoutDetailView(summary: w.summary, samples: w.samples, axis: .constant(.distance)) }
}
#Preview("Delete confirmation, Health") {
    let w = Fixtures.detail()
    NavigationStack {
        WorkoutDetailView(summary: w.summary, samples: w.samples, axis: .constant(.time),
                          deletesFromHealth: true, showsDeleteConfirmation: true)
    }
}
#Preview("Loading") {
    NavigationStack { WorkoutDetailView(summary: Fixtures.summary(), samples: [], isLoading: true, axis: .constant(.time)) }
}
#Preview("Calorie estimate") {
    NavigationStack {
        WorkoutDetailView(summary: Fixtures.calorieSummary(estimate: true, cooldown: true), samples: Fixtures.detail().samples,
                          cooldownSamples: Fixtures.cooldownSamples(), axis: .constant(.time))
    }
    .environment(\.calorieSource, .estimate)
}
#Preview("Calorie estimate chosen, none stored") {
    NavigationStack {
        WorkoutDetailView(summary: Fixtures.calorieSummary(estimate: false, source: nil), samples: Fixtures.detail().samples,
                          axis: .constant(.time))
    }
    .environment(\.calorieSource, .estimate)
}
#endif
