import RowerKit
import SwiftUI

/// Target and ghost bars of a race (UC-14 AC1, UC-06 AC2): "You" with the rowed amount inside and the
/// remaining amount at its right end, "Ghost" with its amount, the lead large beside the bars.
/// Self-contained: sizes itself to the width it gets. Colours do not judge.
struct GhostLaneView: View {
    let status: GhostStatus
    let snapshot: SessionSnapshot
    /// Compact layout: slimmer bars and a smaller lead.
    var compact = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: compact ? 4 : 8) {
                TargetBar(title: "You", fraction: status.ownFraction, done: TargetBars.ownText(snapshot: snapshot),
                          remaining: TargetBars.remainingValue(snapshot), compact: compact, fill: AnyShapeStyle(.tint.opacity(0.45)))
                TargetBar(title: "Ghost", fraction: status.ghostFraction, done: TargetBars.metersText(status.ghostMeters),
                          remaining: nil, compact: compact, fill: AnyShapeStyle(.secondary.opacity(0.35)))
            }
            Text("\(Self.leadText(status.lead)) m")
                .font((compact ? Font.title3 : Font.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit().bold())
                .lineLimit(1).minimumScaleFactor(0.5)
                // Fixed slot (widest expected "\u{2212}888 m") so the bars keep their length.
                .frame(width: compact ? 78 : 150, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(lead: status.lead))
        .accessibilityIdentifier("live.ghostLane")
    }

    /// "+12 m", "−8 m", "0 m".
    nonisolated static func leadText(_ lead: Int) -> String {
        let count = LiveMetric.formatCount(abs(lead))
        return lead > 0 ? "+\(count)" : lead < 0 ? "\u{2212}\(count)" : count
    }

    static func accessibilityLabel(lead: Int) -> LocalizedStringKey {
        let count = LiveMetric.formatCount(abs(lead))
        if lead > 0 { return "Ghost, \(count) m ahead" }
        if lead < 0 { return "Ghost, \(count) m behind" }
        return "Ghost, level"
    }
}

#if DEBUG
#Preview("Ghost ahead") {
    GhostLaneView(status: Fixtures.ghostStatus(lead: 12, own: 0.45, ghost: 0.4), snapshot: Fixtures.ghostSnapshot(own: 0.45)).padding()
}
#Preview("Ghost behind") {
    GhostLaneView(status: Fixtures.ghostStatus(lead: -8, own: 0.4, ghost: 0.44), snapshot: Fixtures.ghostSnapshot(own: 0.4)).padding()
}
#Preview("Ghost level") {
    GhostLaneView(status: Fixtures.ghostStatus(lead: 0, own: 0.3, ghost: 0.3), snapshot: Fixtures.ghostSnapshot(own: 0.3)).padding()
}
#Preview("Ghost compact") {
    GhostLaneView(status: Fixtures.ghostStatus(lead: 12, own: 0.45, ghost: 0.4), snapshot: Fixtures.ghostSnapshot(own: 0.45),
                  compact: true).frame(width: 288).padding()
}
#Preview("Target bar") {
    TargetBarView(snapshot: Fixtures.ghostSnapshot(own: 0.62)).padding()
}
#Preview("Target bar, time") {
    TargetBarView(snapshot: Fixtures.snapshot(elapsed: .seconds(480), target: .time(seconds: 1_200), progress: 0.4, remaining: 720)).padding()
}
#Preview("Target bar compact") {
    TargetBarView(snapshot: Fixtures.ghostSnapshot(own: 0.62), compact: true).frame(width: 288).padding()
}
#endif

/// Single "Target" bar without a ghost: done amount inside, remaining at the right end.
struct TargetBarView: View {
    let snapshot: SessionSnapshot
    var compact = false
    /// When `snapshot` arrived (time targets run on from it, S09c Decision 19).
    var receivedAt = Date.now

    var body: some View {
        let timed = ProgressFraction.isTimeBased(snapshot.target)
        TimedFraction(timed: timed, running: snapshot.phase == .running, value: { now in
            ProgressFraction.value(target: snapshot.target, snapshot: snapshot, receivedAt: receivedAt, now: now)
        }) { fraction in
            TargetBar(title: "Target", fraction: fraction, done: TargetBars.doneText(snapshot),
                      remaining: TargetBars.remainingValue(snapshot), compact: compact,
                      fill: AnyShapeStyle(.tint.opacity(0.45)), smooths: !timed)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.targetBar")
    }
}

/// One labelled bar: the fill carries the done text at its start, the remaining text sits at the right end.
private struct TargetBar: View {
    let title: LocalizedStringKey
    let fraction: Double
    let done: String
    let remaining: String?
    let compact: Bool
    let fill: AnyShapeStyle
    var smooths = true

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(compact ? .caption : .subheadline).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: compact ? 44 : 56, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.quaternary)
                    SmoothFill(fraction: fraction, width: geometry.size.width, fill: fill, smooths: smooths)
                    HStack(spacing: 6) {
                        Text(verbatim: done).bold()
                        Spacer(minLength: 4)
                        if let remaining { Text("\(remaining) left") }
                    }
                    .font((compact ? Font.caption : Font.subheadline).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(height: compact ? 24 : 30)
        }
    }
}

/// Texts of the target and ghost bars (pure rules, unit tested).
enum TargetBars {
    /// "1,240 m".
    nonisolated static func metersText(_ meters: Int) -> String { "\(LiveMetric.formatCount(meters)) m" }

    /// Rowed amount in the unit of the target.
    @MainActor static func doneText(_ snapshot: SessionSnapshot) -> String {
        switch snapshot.target {
        case .time, .program: LiveMetric.formatTime(snapshot.elapsed)
        case .distance, .intervals, .none: metersText(snapshot.distanceMeters)
        case .calories: CalorieText.amountText(snapshot.shownCalories.kcal, isEstimate: snapshot.shownCalories.isEstimate)
        case .strokes: LiveMetric.formatCount(snapshot.strokes)
        }
    }

    /// With a ghost the own bar always shows the distance, as the ghost bar does.
    @MainActor static func ownText(snapshot: SessionSnapshot) -> String {
        metersText(snapshot.distanceMeters)
    }

    /// Remaining amount with unit ("760 m", "12:00"), `nil` when the target has none.
    @MainActor static func remainingValue(_ snapshot: SessionSnapshot) -> String? {
        guard let remaining = snapshot.targetRemaining, let target = snapshot.target else { return nil }
        let value = LiveView.remainingText(remaining, target: target)
        switch target {
        case .distance: return "\(value) m"
        case .calories: return CalorieText.amountText(remaining, isEstimate: snapshot.shownCalories.isEstimate)
        default: return value
        }
    }
}

