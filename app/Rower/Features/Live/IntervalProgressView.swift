import RowerKit
import SwiftUI

/// Interval progress on the live screen (S06 Decision 23, UC-10 AC3, UC-26 AC2): phase and
/// repetition, the remaining phase value, the phase progress and the next phase.
struct IntervalProgressView: View {
    let status: IntervalStatus
    var compact = false
    /// For the clock driven phase bar (S09c Decision 19); the defaults suit previews.
    var target: SessionTarget?
    var snapshot: SessionSnapshot?
    var receivedAt = Date.now

    static let workColor = Color.orange
    static let restColor = Color.teal
    /// Done part of the phase progress, as in the program profile (S06 C2 K6).
    static let doneColor = ProgramProfileChart.doneColor

    private var color: Color { status.isWork ? Self.workColor : Self.restColor }

    var body: some View {
        if compact {
            compactBody
        } else {
            fullBody
        }
    }

    private var fullBody: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                phaseLabel
                Text(verbatim: repetitionText).font(.title3.monospacedDigit().bold())
            }
            remaining
            phaseBar
            nextLine.font(.title3).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.interval")
    }

    /// One row "Work 3/8 · 0:42" plus the phase progress.
    private var compactBody: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                phaseLabel
                Text(verbatim: "\(repetitionText) · \(remainingText)")
                    .font(status.countdown != nil ? .title3.monospacedDigit().bold() : .title3.monospacedDigit())
                    .foregroundStyle(status.countdown != nil ? color : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if status.remainingMeters != nil { Text("m").font(.title3).lineLimit(1) }
            }
            phaseBar
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.interval")
    }

    private var timed: Bool { status.remainingSeconds != nil && snapshot != nil }

    /// The phase progress; a time phase is drawn per frame.
    private var phaseBar: some View {
        TimedFraction(timed: timed, running: snapshot?.phase == .running, value: { now in
            guard let snapshot else { return status.progress }
            return ProgressFraction.intervalValue(status: status, target: target, snapshot: snapshot,
                                                  receivedAt: receivedAt, now: now)
        }) { fraction in
            ProgressBarView(fraction: fraction, color: Self.doneColor, smooths: !timed)
        }
    }

    private var phaseLabel: some View {
        Group {
            if status.isWork { Text("Work") } else { Text("Rest") }
        }
        .font(.headline)
        .foregroundStyle(.black)
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(color, in: Capsule())
        .lineLimit(1)
        .fixedSize()
    }

    private var repetitionText: String { Self.repetitionText(status) }

    private var remainingText: String { Self.remainingText(status) }

    /// "3/8" (also used by the Picture in Picture window).
    static func repetitionText(_ status: IntervalStatus) -> String { "\(status.repetition)/\(status.repetitions)" }

    /// "0:42" for a time phase, "250" for a distance phase (the unit is the caller's).
    static func remainingText(_ status: IntervalStatus) -> String {
        if let seconds = status.remainingSeconds { return IntervalFormat.time(seconds: seconds) }
        return LiveMetric.formatCount(status.remainingMeters ?? 0)
    }

    @ViewBuilder private var remaining: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if status.countdown != nil {
                Text(verbatim: remainingText)
                    .font(.largeTitle.monospacedDigit().bold())
                    .foregroundStyle(color)
            } else {
                Text(verbatim: remainingText).font(.title.monospacedDigit())
            }
            if status.remainingMeters != nil { Text("m").font(.title3) }
        }
    }

    @ViewBuilder private var nextLine: some View {
        if let next = status.next {
            if next.isWork {
                Text("Next: Work \(IntervalFormat.length(next.phase.length))")
            } else {
                Text("Next: Rest \(IntervalFormat.length(next.phase.length))")
            }
        } else {
            Text("Next: Finish")
        }
    }
}

#if DEBUG
#Preview("Work") { IntervalProgressView(status: Fixtures.intervalWork).padding() }
#Preview("Rest countdown") { IntervalProgressView(status: Fixtures.intervalRestCountdown).padding() }
#Preview("Last work") { IntervalProgressView(status: Fixtures.intervalLastWork).padding() }
#Preview("Compact") { IntervalProgressView(status: Fixtures.intervalWork, compact: true).frame(width: 288).padding() }
#endif
