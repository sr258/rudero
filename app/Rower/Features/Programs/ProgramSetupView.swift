import RowerKit
import SwiftUI

/// Setup of one resistance program: duration and highest level (UC-11 AC2, AC3). The values are
/// remembered by the caller on Start only (S06 C1 K2).
struct ProgramSetupView: View {
    let program: ResistanceProgram
    let levelRange: ClosedRange<Int>
    let onStart: (ProgramRun) -> Void
    @State private var minutes: Int
    @State private var peak: Int

    init(program: ResistanceProgram, levelRange: ClosedRange<Int> = 1...24, initial: ProgramRun,
         onStart: @escaping (ProgramRun) -> Void = { _ in }) {
        self.program = program
        self.levelRange = levelRange
        self.onStart = onStart
        _minutes = State(initialValue: initial.minutes)
        _peak = State(initialValue: min(max(initial.peakLevel, levelRange.lowerBound), levelRange.upperBound))
    }

    private var run: ProgramRun { ProgramRun(programID: program.id, minutes: minutes, peakLevel: peak) }
    private var levels: [Int] { program.levels(peak: peak, range: levelRange) }

    var body: some View {
        Form {
            Section {
                ProgramProfileChart(levels: levels, range: levelRange, height: 160, showsAxis: true)
                    .padding(.vertical, 4)
                Text("Levels \(levels.min() ?? peak)–\(levels.max() ?? peak)")
                    .foregroundStyle(.secondary)
            }
            Section {
                Stepper(value: $minutes, in: ResistanceProgram.minutesRange) {
                    Text("Duration \(minutes) min")
                }
                Stepper(value: $peak, in: levelRange) {
                    Text("Highest level \(peak)")
                }
            }
            Section {
                Button { onStart(run) } label: {
                    Text("Start").bold().frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("programs.start")
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle(Text(ProgramName.key(for: program)))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#if DEBUG
#Preview("Program setup") {
    NavigationStack {
        ProgramSetupView(program: ResistanceProgram.classic[0],
                         initial: ProgramRun(programID: 0, minutes: 15, peakLevel: 12))
    }
}
#Preview("Program setup: high peak") {
    NavigationStack {
        ProgramSetupView(program: ResistanceProgram.classic[0],
                         initial: ProgramRun(programID: 0, minutes: 15, peakLevel: 24))
    }
}
#endif
