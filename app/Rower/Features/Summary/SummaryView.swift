import RowerKit
import SwiftUI

enum SummaryMode {
    case normal
    /// Restored after the app was closed during a session (UC-16 AC3).
    case recovered
    /// Demo session: nothing is stored (UC-04 AC3).
    case demo
}

/// Text rules of the summary (UC-14 AC4, UC-19 AC4).
enum SummaryRules {
    /// Result row text of a race against a ghost.
    static func ghostText(_ result: GhostResult, locale: Locale = .current) -> String {
        func measure(_ measure: GhostResult.Measure) -> String {
            switch measure {
            case .seconds(let value):
                return "\(value.formatted(.number.precision(.fractionLength(1)).locale(locale))) s"
            case .meters(let value):
                return "\(LiveMetric.formatCount(value, locale: locale)) m"
            }
        }
        switch result {
        case .beaten(let by): return String(localized: "Beaten by \(measure(by))")
        case .behind(let by): return String(localized: "Ahead by \(measure(by))")
        case .level: return String(localized: "Level")
        case .notFinished: return String(localized: "Not finished")
        }
    }

    /// A new personal best of the ended workout against the current list (demo: the examples).
    /// `level` is the ended workout's own dominant level, `levels` the one of the list (UC-19 AC4).
    static func isNewPersonalBest(_ summary: WorkoutSummary, level: Int? = nil, among current: [WorkoutSummary],
                                  levels: [UUID: Int] = [:]) -> Bool {
        PersonalBests.isNewBest(summary, level: level, among: current, levels: levels)
    }
}

/// Width rule of the summary's two-column layout (UC-16 AC5, I-11): two columns only when the
/// values column beside the fixed right column still fits two columns of `WorkoutValuesGrid`;
/// never one narrow column of values beside the buttons.
enum SummaryLayout {
    /// Padding around the values column.
    static let valuesPadding: CGFloat = 16
    /// Room for a scroller that takes layout width (macOS with a mouse attached).
    static var scrollerAllowance: CGFloat {
        #if os(macOS)
        16
        #else
        0
        #endif
    }

    /// Width of the fixed right column with title, results and actions.
    static func railWidth(large: Bool) -> CGFloat { large ? 320 : 230 }

    /// The narrowest width with two columns: two grid columns and their gap, the padding, the
    /// scroller allowance and the right column.
    static func switchWidth(large: Bool) -> CGFloat {
        2 * WorkoutValuesGrid.minimumColumnWidth(large: large) + WorkoutValuesGrid.columnSpacing
            + 2 * valuesPadding + scrollerAllowance + railWidth(large: large)
    }

    /// Two columns from the switch width on; `large` is the figure size used beside the rail.
    static func twoColumns(width: CGFloat, large: Bool = true) -> Bool {
        width >= switchWidth(large: large)
    }
}

/// Summary of an ended or recovered workout with Save and Discard (UC-16 AC1, AC2).
struct SummaryView: View {
    let summary: WorkoutSummary
    /// Recorded seconds for the charts and splits; empty hides them.
    let samples: [WorkoutSample]
    /// Samples of the cooldown (`summary.cooldown`): level range and heart rate of its section.
    var cooldownSamples: [WorkoutSample] = []
    var mode: SummaryMode = .normal
    /// Zones of the current profile; `nil` hides the time in zones.
    var zones: HeartRateZones?
    /// The workout store runs in memory only; saving will not last (Decision 11).
    var storeUnavailable = false
    /// The result against the ghost of a race (UC-14 AC4).
    var ghostResult: GhostResult?
    var isNewPersonalBest = false
    var onSave: () -> Void = {}
    var onDiscard: () -> Void = {}
    var onDone: () -> Void = {}
    @State private var confirmDiscard = false

    /// The program profile is shown for program workouts with samples whose program is known.
    static func showsProgramProfile(target: SessionTarget?, samples: [WorkoutSample]) -> Bool {
        guard !samples.isEmpty, case .program(let run) = target else { return false }
        return ProgramProfileSection.program(for: run) != nil
    }

    /// Two columns on wide screens (iPad, Mac, wide window) and on wide-and-short ones (iPhone landscape),
    /// when the values beside the right column still fit two grid columns (`SummaryLayout`).
    static func usesTwoColumns(for size: CGSize) -> Bool {
        SummaryLayout.twoColumns(width: size.width, large: usesLargeFigures(for: size))
    }

    /// Larger key figures where there is height for them (iPad, Mac), readable from the rowing seat.
    static func usesLargeFigures(for size: CGSize) -> Bool {
        size.height >= 500
    }

    /// Width of the fixed right column with title, results and actions.
    static func railWidth(for size: CGSize) -> CGFloat {
        SummaryLayout.railWidth(large: usesLargeFigures(for: size))
    }

    var body: some View {
        GeometryReader { geometry in
            if Self.usesTwoColumns(for: geometry.size) {
                twoColumnLayout(geometry.size)
            } else {
                portraitLayout
            }
        }
        .alert("Discard workout?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive, action: onDiscard)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var portraitLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                recoveredNote
                header
                WorkoutValuesGrid(summary: summary)
                calorieNote
                cooldownSection(large: false)
                details
            }
            .padding()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            buttons
                .frame(maxWidth: 480)
                .padding()
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
    }

    /// Values scroll on the left and take the remaining width; title, results and actions stay in a fixed right column.
    private func twoColumnLayout(_ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    WorkoutValuesGrid(summary: summary, large: Self.usesLargeFigures(for: size))
                    calorieNote
                    cooldownSection(large: Self.usesLargeFigures(for: size))
                    details
                }
                .padding(SummaryLayout.valuesPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        recoveredNote
                        header
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                buttons
            }
            .padding()
            .frame(width: Self.railWidth(for: size))
            .frame(maxHeight: .infinity)
            .background(.bar)
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private var calorieNote: some View {
        CalorieNote(summary: summary)
    }

    @ViewBuilder private func cooldownSection(large: Bool) -> some View {
        if let cooldown = summary.cooldown {
            CooldownSection(cooldown: cooldown, samples: cooldownSamples, large: large)
        }
    }

    @ViewBuilder private var recoveredNote: some View {
        if mode == .recovered {
            Text("Recovered after the app was closed")
                .font(.subheadline)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("summary.recoveredNote")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            title.font(.largeTitle.bold()).accessibilityIdentifier("summary.title")
            Text(summary.startDate, format: .dateTime.year().month().day().hour().minute())
                .foregroundStyle(.secondary)
            if summary.targetReached {
                Label("Target reached", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            }
            if isNewPersonalBest {
                Label("New personal best", systemImage: "trophy.fill")
                    .font(.headline)
                    .accessibilityIdentifier("summary.newPersonalBest")
            }
            // The race result with the other results at the top, not as a lone row below the values.
            if let ghostResult {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ghost").font(.subheadline).foregroundStyle(.secondary)
                    Text(verbatim: SummaryRules.ghostText(ghostResult)).font(.title3.bold())
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("summary.ghostResult")
            }
            if mode == .demo {
                Text("Demo – not saved")
                    .font(.subheadline).bold()
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.tint.opacity(0.2), in: Capsule())
                    .accessibilityIdentifier("summary.demoBadge")
            }
        }
    }

    @ViewBuilder private var details: some View {
        HeartRateZonesSection(samples: samples, zones: zones)
        if !samples.isEmpty {
            if case .program(let run) = summary.target,
               Self.showsProgramProfile(target: summary.target, samples: samples) {
                ProgramProfileSection(run: run, elapsed: summary.elapsed, samples: samples)
            }
            WorkoutChartsView(samples: samples, axis: .time, zones: zones)
            WorkoutResultsTable(target: summary.target, samples: samples)
        }
    }

    @ViewBuilder private var title: some View {
        if let target = summary.target {
            TargetPickerView.label(target, calorieSource: summary.calorieSource ?? .console)
        } else {
            Text("Just row")
        }
    }

    /// Main action 12 mm (77 pt), secondary 44 pt, 20 pt gap (NFR-22).
    private var buttons: some View {
        VStack(spacing: 20) {
            if mode == .demo {
                Button(action: onDone) {
                    Text("Done").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 77)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("summary.done")
            } else {
                if storeUnavailable {
                    Text("Workouts cannot be saved right now.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("summary.storeNotice")
                }
                Button(action: onSave) {
                    Text("Save").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 77)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("summary.save")
                Button(role: .destructive) { confirmDiscard = true } label: {
                    Text("Discard").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 44)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("summary.discard")
            }
        }
        .controlSize(.large)
    }
}

#if DEBUG
#Preview("Just row") { SummaryView(summary: Fixtures.detail().summary, samples: Fixtures.detail().samples) }
#Preview("Program") { SummaryView(summary: Fixtures.programDetail().summary, samples: Fixtures.programDetail().samples) }
#Preview("Target reached") { SummaryView(summary: Fixtures.summary(target: .distance(meters: 6_000), reached: true), samples: []) }
#Preview("No heart rate") { SummaryView(summary: Fixtures.summary(heartRate: false), samples: []) }
#Preview("Zones") { SummaryView(summary: Fixtures.detail().summary, samples: Fixtures.detail().samples, zones: Fixtures.zones) }
#Preview("Recovered") { SummaryView(summary: Fixtures.summary(), samples: [], mode: .recovered) }
#Preview("Demo") { SummaryView(summary: Fixtures.summary(), samples: [], mode: .demo) }
#Preview("Store unavailable") { SummaryView(summary: Fixtures.summary(), samples: [], storeUnavailable: true) }
#Preview("Ghost beaten") {
    SummaryView(summary: Fixtures.summary(target: .distance(meters: 2_000), reached: true), samples: [],
                ghostResult: .beaten(by: .seconds(4.3)), isNewPersonalBest: true)
}
#Preview("Ghost ahead, metres") {
    SummaryView(summary: Fixtures.summary(target: .time(seconds: 1_800), reached: true), samples: [],
                ghostResult: .behind(by: .meters(24)))
}
#Preview("Ghost not finished") {
    SummaryView(summary: Fixtures.summary(target: .distance(meters: 2_000)), samples: [], ghostResult: .notFinished)
}
#Preview("Extreme values") { SummaryView(summary: Fixtures.extremeSummary(), samples: []) }
#Preview("At the switch width: two columns") {
    SummaryView(summary: Fixtures.detail().summary, samples: Fixtures.detail().samples)
        .frame(width: SummaryLayout.switchWidth(large: true), height: 640)
}
#Preview("Below the switch width: one column") {
    SummaryView(summary: Fixtures.detail().summary, samples: Fixtures.detail().samples)
        .frame(width: SummaryLayout.switchWidth(large: true) - 1, height: 640)
}
#Preview("Calorie estimate") {
    SummaryView(summary: Fixtures.calorieSummary(estimate: true), samples: []).environment(\.calorieSource, .estimate)
}
#Preview("Calorie estimate chosen, none stored") {
    SummaryView(summary: Fixtures.calorieSummary(estimate: false, source: nil), samples: [])
        .environment(\.calorieSource, .estimate)
}
#Preview("Calorie estimate with a cooldown") {
    SummaryView(summary: Fixtures.calorieSummary(estimate: true, cooldown: true), samples: Fixtures.detail().samples,
                cooldownSamples: Fixtures.cooldownSamples())
        .environment(\.calorieSource, .estimate)
}
#endif
