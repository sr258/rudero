import RowerKit
import SwiftUI

/// The last-used duration and highest level, shared by all programs (UC-11 AC2, AC3; S06 C1 K2).
/// Written when a program is started; leaving the setup with Back discards changes.
enum ProgramMemory {
    static let minutesKey = "program.minutes"
    static let peakKey = "program.peak"

    /// The remembered values applied to `program`: minutes clamped to 10…99 (default 15), highest
    /// level clamped to `range` (default the middle of `range`).
    static func run(for program: ResistanceProgram, range: ClosedRange<Int>,
                    defaults: UserDefaults = .standard) -> ProgramRun {
        let minutes = defaults.object(forKey: minutesKey) as? Int ?? ResistanceProgram.defaultMinutes
        let peak = defaults.object(forKey: peakKey) as? Int ?? ResistanceProgram.defaultPeak(range: range)
        return ProgramRun(programID: program.id,
                          minutes: min(max(minutes, ResistanceProgram.minutesRange.lowerBound),
                                       ResistanceProgram.minutesRange.upperBound),
                          peakLevel: min(max(peak, range.lowerBound), range.upperBound))
    }

    static func remember(_ run: ProgramRun, defaults: UserDefaults = .standard) {
        defaults.set(run.minutes, forKey: minutesKey)
        defaults.set(run.peakLevel, forKey: peakKey)
    }
}

/// The classic resistance programs (UC-11 AC1). Value view; the sheet chrome is `ProgramSheet`.
struct ProgramListView: View {
    var levelRange: ClosedRange<Int> = 1...24
    /// The shared last-used duration and highest level (`nil`: the middle of `levelRange`).
    var minutes = ResistanceProgram.defaultMinutes
    var peak: Int?
    var onSelect: (ResistanceProgram) -> Void = { _ in }

    var body: some View {
        List(ResistanceProgram.classic) { program in
            let run = ProgramRun(programID: program.id, minutes: minutes,
                                 peakLevel: peak ?? ResistanceProgram.defaultPeak(range: levelRange))
            Button { onSelect(program) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(ProgramName.key(for: program)).bold()
                        Spacer()
                        Text("\(run.minutes) min").foregroundStyle(.secondary)
                    }
                    ProgramProfileChart(levels: program.levels(peak: run.peakLevel, range: levelRange), range: levelRange,
                                        height: 56)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("programs.row")
        }
        #if os(macOS)
        .padding(.bottom)
        #endif
    }
}

/// Sheet chrome for the programs flow: list and setup (Decisions 16, 21).
struct ProgramSheet: View {
    @Environment(\.dismiss) private var dismiss
    let levelRange: ClosedRange<Int>
    let onStart: (ProgramRun) -> Void

    @State private var selected: ResistanceProgram?
    /// Read once; the sheet closes on Start, the only place the values change.
    private let remembered: ProgramRun

    init(levelRange: ClosedRange<Int>, onStart: @escaping (ProgramRun) -> Void) {
        self.levelRange = levelRange
        self.onStart = onStart
        remembered = ProgramMemory.run(for: ResistanceProgram.classic[0], range: levelRange)
    }

    var body: some View {
        NavigationStack {
            ProgramListView(levelRange: levelRange, minutes: remembered.minutes, peak: remembered.peakLevel,
                            onSelect: { selected = $0 })
                .navigationTitle(Text("Programs"))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
                .navigationDestination(item: $selected) { program in
                    ProgramSetupView(program: program, levelRange: levelRange,
                                     initial: ProgramMemory.run(for: program, range: levelRange),
                                     onStart: { run in
                                         ProgramMemory.remember(run)
                                         dismiss()
                                         onStart(run)
                                     })
                }
        }
        #if os(macOS)
        // A List in a NavigationStack has no ideal size on macOS: without a frame the sheet shrinks
        // to its toolbar (I-10).
        .frame(minWidth: 480, idealWidth: 560, minHeight: 420, idealHeight: 560)
        #endif
    }
}

#if DEBUG
#Preview("Programs: list") { ProgramListView() }
#endif
