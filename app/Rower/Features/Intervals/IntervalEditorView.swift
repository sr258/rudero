import RowerKit
import SwiftUI

/// Editor of one interval workout (UC-10 AC1, AC2). Edits a local copy; Save hands it out,
/// Cancel discards the edits.
struct IntervalEditorView: View {
    @State private var workout: IntervalWorkout
    let showsLevels: Bool
    let levelRange: ClosedRange<Int>
    let onSave: (IntervalWorkout) -> Void
    let onCancel: () -> Void

    init(workout: IntervalWorkout, showsLevels: Bool = true, levelRange: ClosedRange<Int> = 1...24,
         onSave: @escaping (IntervalWorkout) -> Void = { _ in }, onCancel: @escaping () -> Void = {}) {
        _workout = State(initialValue: workout)
        self.showsLevels = showsLevels
        self.levelRange = levelRange
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var trimmedName: String { workout.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField(text: $workout.name, prompt: IntervalFormat.structure(workout)) {
                    Text("Name")
                }
                .accessibilityIdentifier("intervals.name")
                .onChange(of: workout.name) { _, name in
                    if name.count > IntervalFormat.nameLimit { workout.name = String(name.prefix(IntervalFormat.nameLimit)) }
                }
                Stepper(value: $workout.repetitions, in: IntervalWorkout.repetitionRange) {
                    Text("Repetitions \(workout.repetitions)")
                }
            } footer: {
                Text("Work and rest phases repeat. The pacer and announcements follow each phase.")
            }
            PhaseSection(title: "Work", isWork: true, phase: $workout.work,
                         showsLevels: showsLevels, levelRange: levelRange)
            PhaseSection(title: "Rest", isWork: false, phase: $workout.rest,
                         showsLevels: showsLevels, levelRange: levelRange)
            Section {} footer: { IntervalFormat.total(workout) }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle(Text("Interval workout"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var saved = workout
                    saved.name = trimmedName
                    onSave(saved)
                }
                .disabled(trimmedName.count > IntervalFormat.nameLimit)
                .accessibilityIdentifier("intervals.save")
            }
        }
    }
}

/// Values a phase gets when the editor switches it to distance or turns on its own level.
enum IntervalEditorDefaults {
    static func meters(isWork: Bool) -> Int { isWork ? 500 : 200 }

    static func level(isWork: Bool, range: ClosedRange<Int>) -> Int {
        min(max(isWork ? 12 : 6, range.lowerBound), range.upperBound)
    }
}

/// Work or rest part of the editor.
private struct PhaseSection: View {
    let title: LocalizedStringKey
    let isWork: Bool
    @Binding var phase: IntervalPhase
    let showsLevels: Bool
    let levelRange: ClosedRange<Int>

    private enum Kind: Hashable { case time, distance }

    private var kind: Binding<Kind> {
        Binding {
            if case .distance = phase.length { .distance } else { .time }
        } set: { new in
            switch new {
            case .time: phase.length = .time(seconds: 60)
            case .distance: phase.length = .distance(meters: IntervalEditorDefaults.meters(isWork: isWork))
            }
        }
    }

    private var value: Binding<Int> {
        Binding {
            switch phase.length {
            case .time(let seconds): seconds
            case .distance(let meters): meters
            }
        } set: { new in
            switch phase.length {
            case .time: phase.length = .time(seconds: new)
            case .distance: phase.length = .distance(meters: new)
            }
        }
    }

    private var valueRange: ClosedRange<Int> {
        switch phase.length {
        case .time: isWork ? IntervalWorkout.workSeconds : IntervalWorkout.restSeconds
        case .distance: isWork ? IntervalWorkout.workMeters : IntervalWorkout.restMeters
        }
    }

    private var step: Int {
        if case .distance = phase.length { IntervalWorkout.metersStep } else { IntervalWorkout.secondsStep }
    }

    var body: some View {
        Section {
            Picker("Type", selection: kind) {
                Text("Time").tag(Kind.time)
                Text("Distance").tag(Kind.distance)
            }
            .pickerStyle(.segmented)
            Stepper(value: value, in: valueRange, step: step) {
                HStack {
                    Text("Length")
                    Spacer()
                    IntervalFormat.length(phase.length).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if showsLevels {
                Toggle("Own level", isOn: levelOn)
                if let level = phase.level {
                    Stepper(value: Binding(get: { level }, set: { phase.level = $0 }), in: levelRange) {
                        Text("Level \(level)")
                    }
                }
            }
            Toggle("Pacer stroke rate", isOn: strokeRateOn)
            if let rate = phase.strokeRate {
                Stepper(value: Binding(get: { rate }, set: { phase.strokeRate = $0 }),
                        in: IntervalWorkout.strokeRateRange) {
                    Text("Stroke rate \(rate)")
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text("Used by the pacer.")
        }
    }

    private var levelOn: Binding<Bool> {
        Binding {
            phase.level != nil
        } set: { on in
            phase.level = on ? IntervalEditorDefaults.level(isWork: isWork, range: levelRange) : nil
        }
    }

    private var strokeRateOn: Binding<Bool> {
        Binding { phase.strokeRate != nil } set: { phase.strokeRate = $0 ? 24 : nil }
    }
}

#if DEBUG
#Preview("Interval editor: time") { NavigationStack { IntervalEditorView(workout: .new) } }
#Preview("Interval editor: distance, levels") {
    NavigationStack { IntervalEditorView(workout: Fixtures.distanceIntervals) }
}
#Preview("Interval editor: manual rower") {
    NavigationStack { IntervalEditorView(workout: Fixtures.distanceIntervals, showsLevels: false) }
}
#endif
