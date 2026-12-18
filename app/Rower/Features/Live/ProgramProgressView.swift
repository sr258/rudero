import RowerKit
import SwiftUI

/// Resistance program progress on the live screen (S06 Decision 24, UC-11 AC4, UC-26 AC2):
/// the profile with the current segment, the remaining time and the next different level
/// ("Next: Finish" in the last run, S06 C1 K7). The profile shows in every layout, a smaller
/// one in compact (S06 C2 K6).
struct ProgramProgressView: View {
    let status: ProgramStatus
    let levelRange: ClosedRange<Int>
    /// Current position in segments (0…20) for the done part and the marker.
    let position: Double
    var compact = false

    var body: some View {
        if compact {
            compactBody
        } else {
            fullBody
        }
    }

    private var fullBody: some View {
        VStack(spacing: 6) {
            chart(height: 72)
            HStack {
                Text("Remaining \(IntervalFormat.time(seconds: status.remainingSeconds))")
                Spacer()
                nextText
            }
            .font(.title3.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.program")
    }

    /// A small profile and "Level 12 → 14 in 0:23 · 11:40 left" in one row.
    private var compactBody: some View {
        VStack(spacing: 4) {
            chart(height: 36)
            Text(verbatim: Self.compactText(status, levelRange: levelRange))
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.program")
    }

    /// "Level 12 → 14 in 0:23 · 11:40 left", or "Level 14 · 11:40 left" in the last run (also used
    /// by the Picture in Picture window).
    static func compactText(_ status: ProgramStatus, levelRange: ClosedRange<Int>) -> String {
        let level = currentLevel(status, levelRange: levelRange)
        let remaining = IntervalFormat.time(seconds: status.remainingSeconds)
        if let next = status.nextLevel, let seconds = status.secondsToNext {
            return String(localized: "Level \(level) → \(next) in \(IntervalFormat.time(seconds: seconds)) · \(remaining) left")
        }
        return String(localized: "Level \(level) · \(remaining) left")
    }

    /// The level of the current segment.
    static func currentLevel(_ status: ProgramStatus, levelRange: ClosedRange<Int>) -> Int {
        status.levels.indices.contains(status.segment) ? status.levels[status.segment] : levelRange.lowerBound
    }

    @ViewBuilder private var nextText: some View {
        if let next = status.nextLevel, let seconds = status.secondsToNext {
            Text("Next: \(next) in \(IntervalFormat.time(seconds: seconds))")
        } else {
            Text("Next: Finish")
        }
    }

    private func chart(height: CGFloat) -> some View {
        ProgramProfileChart(levels: status.levels, range: levelRange, position: position, showsMarker: true,
                            height: height)
    }
}

#if DEBUG
#Preview("Program") {
    ProgramProgressView(status: Fixtures.programStatus, levelRange: 1...24,
                        position: Fixtures.programPosition(Fixtures.programStatus)).padding()
}
#Preview("Last run") {
    ProgramProgressView(status: Fixtures.programLastSegment, levelRange: 1...24,
                        position: Fixtures.programPosition(Fixtures.programLastSegment)).padding()
}
#Preview("Compact") {
    ProgramProgressView(status: Fixtures.programStatus, levelRange: 1...24,
                        position: Fixtures.programPosition(Fixtures.programStatus), compact: true)
        .frame(width: 288).padding()
}
#endif
