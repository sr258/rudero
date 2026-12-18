import RowerKit
import SwiftUI

/// Interval workouts to start (UC-10 AC2): the user's own and the presets. Value view; the sheet
/// chrome is `IntervalSheet`.
struct IntervalListView: View {
    var saved: [IntervalWorkout] = []
    var presets: [IntervalWorkout] = IntervalWorkout.presets
    var showsLevels = true
    var onStart: (IntervalWorkout) -> Void = { _ in }
    var onEdit: (IntervalWorkout) -> Void = { _ in }
    var onDuplicate: (IntervalWorkout) -> Void = { _ in }
    var onDelete: (IntervalWorkout) -> Void = { _ in }

    @State private var pendingDelete: IntervalWorkout?

    var body: some View {
        List {
            Section {
                Text("Interval workouts alternate hard work phases with easier rest phases. Each phase can have its own level, the pacer sets a stroke rate, and the app announces every change.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("intervals.explanation")
            }
            if !saved.isEmpty {
                Section("My intervals") {
                    ForEach(saved) { workout in
                        row(workout)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", role: .destructive) { pendingDelete = workout }
                                Button("Duplicate") { onDuplicate(workout) }.tint(.indigo)
                                Button("Edit") { onEdit(workout) }.tint(.orange)
                            }
                            .contextMenu {
                                Button("Edit") { onEdit(workout) }
                                Button("Duplicate") { onDuplicate(workout) }
                                Button("Delete", role: .destructive) { pendingDelete = workout }
                            }
                    }
                }
            }
            Section("Presets") {
                ForEach(presets) { workout in
                    row(workout)
                        .swipeActions(edge: .trailing) {
                            Button("Duplicate") { onDuplicate(workout) }.tint(.indigo)
                        }
                        .contextMenu {
                            Button("Duplicate") { onDuplicate(workout) }
                        }
                }
            }
        }
        .alert(deleteTitle, isPresented: deleteBinding, presenting: pendingDelete) { workout in
            Button("Delete", role: .destructive) { onDelete(workout) }
            Button("Cancel", role: .cancel) {}
        }
        #if os(macOS)
        .padding(.bottom)
        #endif
    }

    private var deleteTitle: Text {
        Text("Delete “\(pendingDelete.map(IntervalFormat.displayString) ?? "")”?")
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func row(_ workout: IntervalWorkout) -> some View {
        Button { onStart(workout) } label: {
            VStack(alignment: .leading, spacing: 2) {
                IntervalFormat.displayName(workout).bold()
                if !workout.name.isEmpty {
                    IntervalFormat.structure(workout).foregroundStyle(.secondary)
                }
                if showsLevels, let hint = IntervalFormat.levelHint(workout) {
                    hint.font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("intervals.row")
    }
}

/// Sheet chrome for the intervals flow: list, editor, New, Cancel (Decisions 16 to 20).
struct IntervalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkoutStore.self) private var store
    let showsLevels: Bool
    let levelRange: ClosedRange<Int>
    let onStart: (IntervalWorkout) -> Void

    @State private var editing: IntervalWorkout?
    /// The saved plans, fetched off the main actor once per store revision (NFR-24).
    @State private var saved: [IntervalWorkout] = []

    var body: some View {
        NavigationStack {
            IntervalListView(
                saved: saved, showsLevels: showsLevels,
                onStart: { workout in
                    dismiss()
                    onStart(workout)
                },
                onEdit: { editing = $0 },
                onDuplicate: { source in
                    var copy = source
                    copy.id = UUID()
                    copy.name = IntervalFormat.copyName(of: source)
                    Task { await store.saveInterval(copy) }
                    editing = copy
                },
                onDelete: { workout in Task { await store.deleteInterval(id: workout.id) } })
            .id(store.revision)
            .task(id: store.revision) { saved = await store.savedIntervals() }
            .navigationTitle(Text("Intervals"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = .new } label: { Label("New", systemImage: "plus") }
                        .accessibilityIdentifier("intervals.new")
                }
            }
            .navigationDestination(item: $editing) { workout in
                IntervalEditorView(
                    workout: workout, showsLevels: showsLevels, levelRange: levelRange,
                    onSave: { saved in
                        Task { await store.saveInterval(saved) }
                        editing = nil
                    },
                    onCancel: { editing = nil })
            }
        }
        #if os(macOS)
        // A List in a NavigationStack has no ideal size on macOS: without a frame the sheet shrinks
        // to its toolbar (I-10).
        .frame(minWidth: 480, idealWidth: 560, minHeight: 420, idealHeight: 560)
        #endif
    }
}

extension IntervalWorkout {
    /// A new workout of the editor: 8 × 1:00 / 1:00 without levels (Decision 18).
    static var new: IntervalWorkout {
        IntervalWorkout(repetitions: 8, work: IntervalPhase(length: .time(seconds: 60)),
                        rest: IntervalPhase(length: .time(seconds: 60)))
    }
}

#if DEBUG
#Preview("Intervals: list") {
    IntervalListView(saved: Fixtures.savedIntervals)
}
#Preview("Intervals: presets only") { IntervalListView() }
#endif
