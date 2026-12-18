import RowerKit
import SwiftUI

/// Text rules of the delete confirmations (UC-17 AC3).
enum HistoryRules {
    /// "Race this workout" shows for workouts `GhostReferences` accepts (UC-18 AC3).
    static func showsRace(_ summary: WorkoutSummary) -> Bool {
        !GhostReferences.candidates([summary]).isEmpty
    }

    /// It is enabled like Row again, and only once the samples are loaded, so a tap never falls
    /// back to a fixed pace silently.
    static func canRace(_ summary: WorkoutSummary, canRowAgain: Bool, samplesLoaded: Bool) -> Bool {
        showsRace(summary) && canRowAgain && samplesLoaded
    }

    /// Confirmation message of "Delete workout?"; names Health only while the delete reaches it.
    static func deleteMessage(deletesFromHealth: Bool) -> String {
        deletesFromHealth ? String(localized: "It is also removed from Apple Health.") : ""
    }
}

/// Saved workouts grouped by week with a type filter (UC-17 AC1–AC3, AC5).
struct HistoryListView: View {
    let sections: [HistorySection]
    @Binding var filter: WorkoutType
    /// Demo example workouts: badge per row, no delete.
    var isDemo = false
    var onDelete: (UUID) -> Void = { _ in }
    /// The delete also removes the workout from Apple Health: adds a note to the confirmation.
    var deletesFromHealth = false
    /// The workouts are still being fetched or grouped off the main actor (NFR-24).
    var isLoading = false
    @State private var pendingDelete: UUID?

    enum EmptyState: Equatable { case noWorkouts, noMatches }

    /// Which empty state shows when no section is left: no filter means no workouts at all.
    static func emptyState(filter: WorkoutType) -> EmptyState { filter == .all ? .noWorkouts : .noMatches }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("history.loading")
            } else if sections.isEmpty {
                Group {
                    switch Self.emptyState(filter: filter) {
                    case .noWorkouts:
                        ContentUnavailableView("No workouts yet", systemImage: "clock.arrow.circlepath")
                    case .noMatches:
                        ContentUnavailableView("No workouts of this type", systemImage: "clock.arrow.circlepath")
                    }
                }
                .accessibilityIdentifier("history.empty")
            } else {
                list
            }
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItem {
                Picker("Type", selection: $filter) {
                    ForEach(WorkoutType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history.filter")
            }
        }
        .alert("Delete workout?", isPresented: Binding(get: { pendingDelete != nil },
                                                      set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let id = pendingDelete { onDelete(id) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            let text = HistoryRules.deleteMessage(deletesFromHealth: deletesFromHealth)
            if !text.isEmpty { Text(verbatim: text) }
        }
    }

    private var list: some View {
        List {
            ForEach(sections, id: \.interval.start) { section in
                Section {
                    ForEach(section.items, id: \.id) { item in
                        NavigationLink(value: item.id) { HistoryRow(summary: item, isDemo: isDemo) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isDemo {
                                    // No destructive role: that removes the row before the
                                    // alert; it goes only after Delete is confirmed (UC-17 AC3).
                                    Button("Delete") { pendingDelete = item.id }
                                        .tint(.red)
                                }
                            }
                    }
                } header: {
                    header(section)
                } footer: {
                    if isDemo && section.interval == sections.last?.interval { Text("Example workouts in demo mode") }
                }
            }
        }
        .accessibilityIdentifier("history.list")
    }

    private func header(_ section: HistorySection) -> some View {
        HStack {
            // The interval ends at the start of the next week; show the last day.
            Text(section.interval.start..<section.interval.end.addingTimeInterval(-1), format: .interval.month().day())
            Spacer()
            Text("\(LiveMetric.formatCount(section.totalDistance)) m")
        }
    }
}

#if DEBUG
#Preview("Weeks") {
    NavigationStack {
        HistoryListView(sections: Fixtures.historySections(), filter: .constant(.all))
    }
}
#Preview("Empty") {
    NavigationStack { HistoryListView(sections: [], filter: .constant(.all)) }
}
#Preview("Loading") {
    NavigationStack { HistoryListView(sections: [], filter: .constant(.all), isLoading: true) }
}
#Preview("Calorie targets on the estimate") {
    NavigationStack {
        HistoryListView(sections: HistorySection.group([Fixtures.calorieSummary(estimate: true),
                                                        Fixtures.calorieSummary(estimate: false, source: .console, number: 2)]),
                        filter: .constant(.all))
    }
    .environment(\.calorieSource, .estimate)
}
#endif
