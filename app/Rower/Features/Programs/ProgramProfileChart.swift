import Charts
import RowerKit
import SwiftUI

/// The program profile (S06 C2 K3), shared by the program list, setup, live screen, summary and
/// detail: a filled, continuous stepped area of the 20 segment levels. With a `position` the
/// done part is green and the rest keeps the accent colour; `showsMarker` adds a line at the
/// current position (live screen).
struct ProgramProfileChart: View {
    let levels: [Int]
    let range: ClosedRange<Int>
    /// Done part in segments (0…20); `nil` shows the whole profile in the accent colour.
    var position: Double?
    var showsMarker = false
    var height: CGFloat = 56
    var showsAxis = false

    static let doneColor = Color.green

    var body: some View {
        let done = position.map { ProgramProfile.outline(levels: levels, to: $0) } ?? []
        let remaining = ProgramProfile.outline(levels: levels, from: position ?? 0)
        Chart {
            part(done, id: "done", color: Self.doneColor)
            part(remaining, id: "remaining", color: .accentColor)
            if showsMarker, let position {
                RuleMark(x: .value("Segment", position))
                    .foregroundStyle(Color.primary)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        // End padding keeps the last segment clear of the trailing y-axis labels (S06 C2 K5).
        .chartXScale(domain: 0...Double(max(levels.count, 1)), range: .plotDimension(endPadding: showsAxis ? 12 : 0))
        .chartYScale(domain: 0...range.upperBound)
        .chartXAxis(.hidden)
        .chartYAxis(showsAxis ? .automatic : .hidden)
        .frame(height: height)
        .accessibilityHidden(true)
    }

    @ChartContentBuilder
    private func part(_ points: [ProgramProfile.Point], id: String, color: Color) -> some ChartContent {
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            AreaMark(x: .value("Segment", point.x), y: .value("Level", point.level),
                     series: .value(Text(verbatim: "part"), id), stacking: .unstacked)
                .foregroundStyle(color.opacity(0.35))
            LineMark(x: .value("Segment", point.x), y: .value("Level", point.level),
                     series: .value(Text(verbatim: "part"), id))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
    }
}

/// Profile of a program workout in the summary and detail (S06 C2 K3), green up to where the
/// workout ended. It shows the levels as rowed (offset included), see `ProgramProfile.rowedLevels`.
struct ProgramProfileSection: View {
    let run: ProgramRun
    let elapsed: Duration
    let samples: [WorkoutSample]

    /// The classic program of the run; `nil` (section hidden) for an unknown program id.
    static func program(for run: ProgramRun) -> ResistanceProgram? {
        ResistanceProgram.classic.first { $0.id == run.programID }
    }

    var body: some View {
        if let program = Self.program(for: run) {
            let levels = ProgramProfile.rowedLevels(program: program, run: run, samples: samples)
            VStack(alignment: .leading, spacing: 10) {
                Text("Program profile").font(.headline)
                ProgramProfileChart(levels: levels, range: 1...max(24, levels.max() ?? 24),
                                    position: run.position(elapsedSeconds: elapsed / .seconds(1)),
                                    height: 100, showsAxis: true)
            }
            .accessibilityIdentifier("detail.programProfile")
        }
    }
}

#if DEBUG
#Preview("Profile") {
    ProgramProfileChart(levels: ResistanceProgram.classic[9].levels(peak: 15, range: 1...24), range: 1...24).padding()
}
#Preview("Profile with axis") {
    ProgramProfileChart(levels: ResistanceProgram.classic[0].levels(peak: 12, range: 1...24), range: 1...24,
                        height: 160, showsAxis: true).padding()
}
#Preview("Progress with marker") {
    ProgramProfileChart(levels: Fixtures.programStatus.levels, range: 1...24, position: 9.5, showsMarker: true,
                        height: 80).padding()
}
#Preview("Summary section, ended early") {
    ProgramProfileSection(run: Fixtures.programRun, elapsed: .seconds(600), samples: []).padding()
}
#endif
