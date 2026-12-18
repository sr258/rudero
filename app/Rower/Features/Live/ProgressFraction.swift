import RowerKit
import SwiftUI

/// Fraction of the live progress bars (UC-06 AC2, S09c Decision 19). Time based bars are computed
/// per frame from the last snapshot; other bars animate between snapshots.
enum ProgressFraction {
    /// The longest time a snapshot is extrapolated: a stalled feed freezes the bar instead of running on.
    nonisolated static let maxExtrapolation: Double = 1.5

    /// Workout seconds now: the snapshot's elapsed time plus the time since it was received (at most
    /// `maxExtrapolation`) while running; exactly the snapshot's elapsed time otherwise.
    nonisolated static func elapsedSeconds(snapshot: SessionSnapshot, receivedAt: Date, now: Date) -> Double {
        let base = snapshot.elapsed / .seconds(1)
        guard snapshot.phase == .running else { return base }
        return base + min(max(0, now.timeIntervalSince(receivedAt)), maxExtrapolation)
    }

    /// Whether the bar of `target` moves with the clock (and is drawn per frame).
    nonisolated static func isTimeBased(_ target: SessionTarget?) -> Bool {
        switch target {
        case .time, .program: true
        default: false
        }
    }

    /// Progress of the target, 0...1. Time and program targets follow the clock, the others the snapshot.
    nonisolated static func value(target: SessionTarget?, snapshot: SessionSnapshot, receivedAt: Date,
                                  now: Date) -> Double {
        let elapsed = elapsedSeconds(snapshot: snapshot, receivedAt: receivedAt, now: now)
        switch target {
        case .time(let seconds): return clamp(elapsed / Double(max(1, seconds)))
        case .program(let run): return clamp(elapsed / Double(max(1, run.totalSeconds)))
        default: return clamp(snapshot.targetProgress ?? 0)
        }
    }

    /// Progress of the current interval phase. A time phase follows the clock, a distance phase the snapshot.
    nonisolated static func intervalValue(status: IntervalStatus, target: SessionTarget?, snapshot: SessionSnapshot,
                                          receivedAt: Date, now: Date) -> Double {
        guard case .intervals(let workout) = target, workout.phases.indices.contains(status.phaseIndex),
              case .time(let seconds) = workout.phases[status.phaseIndex].phase.length else {
            return clamp(status.progress)
        }
        let passed = elapsedSeconds(snapshot: snapshot, receivedAt: receivedAt, now: now) - snapshot.elapsed / .seconds(1)
        return clamp(status.progress + passed / Double(max(1, seconds)))
    }

    /// A fraction that moves backwards (a lane that was extended) jumps instead of running back.
    nonisolated static func animates(from: Double, to: Double) -> Bool { to >= from }

    nonisolated static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}

/// Calls `content` with `value` of the current time, once per frame while `timed` and `running`.
struct TimedFraction<Content: View>: View {
    let timed: Bool
    let running: Bool
    let value: (Date) -> Double
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        if timed {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { context in
                content(value(context.date))
            }
        } else {
            content(value(.now))
        }
    }
}

/// The filled part of a bar. `smooths` runs a linear one-second animation between fractions, except
/// when the fraction moves backwards. Time based bars pass `false`: they are drawn per frame.
struct SmoothFill: View {
    let fraction: Double
    let width: CGFloat
    let fill: AnyShapeStyle
    var smooths = true
    @State private var previous: Double

    init(fraction: Double, width: CGFloat, fill: AnyShapeStyle, smooths: Bool = true) {
        self.fraction = fraction
        self.width = width
        self.fill = fill
        self.smooths = smooths
        _previous = State(initialValue: fraction)
    }

    var body: some View {
        Rectangle().fill(fill)
            .frame(width: width * CGFloat(ProgressFraction.clamp(fraction)))
            .animation(smooths && ProgressFraction.animates(from: previous, to: fraction)
                       ? .linear(duration: 1) : nil, value: fraction)
            .onChange(of: fraction) { _, new in previous = new }
    }
}

/// Plain progress bar of the interval phase.
struct ProgressBarView: View {
    let fraction: Double
    let color: Color
    var smooths = true

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(.quaternary)
                SmoothFill(fraction: fraction, width: geometry.size.width, fill: AnyShapeStyle(color), smooths: smooths)
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityHidden(true) // decorative: the row's text carries the remaining time
    }
}
