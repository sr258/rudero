#if os(iOS) && DEBUG
import CoreGraphics
import RowerKit
import SwiftUI
import Testing
@testable import Rower

/// S11a Decision 1: the level pointer is drawn at every level, rendered like `PiPController.render`
/// (`PiPContentView.renderImage`, 300 × 169 pt, scale 2, light and dark).
@MainActor struct PiPLevelPointerTests {
    private static let scale: CGFloat = 2

    // MARK: pointerCenterY

    @Test func pointerCenterAtLowestHighestAndMiddle() {
        let track: CGFloat = 137
        #expect(PiPLevel(current: 1, range: 1...24).pointerCenterY(trackHeight: track) == track - 8)
        #expect(PiPLevel(current: 24, range: 1...24).pointerCenterY(trackHeight: track) == 8)
        #expect(PiPLevel(current: 32, range: 1...32).pointerCenterY(trackHeight: track) == 8)
        #expect(PiPLevel(current: 17, range: 1...33).pointerCenterY(trackHeight: track) == track / 2)
        // Unclamped in between: level 3 of 1...24 is 2/23 up the track; level 2 (1/23) is still clamped.
        #expect(abs(PiPLevel(current: 3, range: 1...24).pointerCenterY(trackHeight: track)
            - track * (1 - 2.0 / 23)) < 0.0001)
        #expect(PiPLevel(current: 2, range: 1...24).pointerCenterY(trackHeight: track) == track - 8)
    }

    @Test func pointerCenterClampedOutsideTheRange() {
        #expect(PiPLevel(current: 0, range: 1...24).pointerCenterY(trackHeight: 100) == 92)
        #expect(PiPLevel(current: 40, range: 1...24).pointerCenterY(trackHeight: 100) == 8)
        #expect(PiPLevel(current: 5, range: 5...5).pointerCenterY(trackHeight: 100) == 92)
        #expect(PiPLevel(current: 5, range: 1...24).pointerCenterY(trackHeight: 10) == 5)
    }

    @Test func labelStaysInsideTheTrackFrame() {
        let track = PiPContentView.trackHeight
        for range in [1...24, 1...32] {
            for level in range {
                let y = PiPLevel(current: level, range: range).pointerCenterY(trackHeight: track)
                #expect(y - PiPLevel.pointerHeight / 2 >= 0 && y + PiPLevel.pointerHeight / 2 <= track)
            }
        }
    }

    // MARK: Rendered pixels

    @Test(arguments: [1...24, 1...32])
    func pointerDrawnAtEveryLevel(range: ClosedRange<Int>) throws {
        for scheme in [ColorScheme.light, .dark] {
            for level in range {
                let content = Fixtures.pipLevel(level, range: range)
                let count = try pointerPixels(content, scheme: scheme)
                #expect(count >= 20, "level \(level) of \(range), \(scheme): \(count) pointer pixels")
            }
        }
    }

    /// S11a F2: an interval workout at level 17 of 1...24 in every phase the engine produces (work and
    /// rest at their start, middle and end, the rest countdown, the last work phase, distance phases).
    @Test func pointerDrawnInEveryIntervalPhase() throws {
        let info = DeviceInfo(isMetric: true, kind: .motorised, typeCode: 0x52, levelRange: 1...24)
        let timed = Fixtures.timedIntervals
        func status(_ index: Int, work: Bool, rep: Int, seconds: Int?, meters: Int?, progress: Double,
                    countdown: Int? = nil, reps: Int = 8) -> IntervalStatus {
            IntervalStatus(phaseIndex: index, isWork: work, repetition: rep, repetitions: reps,
                           remainingSeconds: seconds, remainingMeters: meters, progress: progress,
                           next: timed.phases.indices.contains(index + 1) ? timed.phases[index + 1] : nil,
                           countdown: countdown, strokeRate: nil)
        }
        let phases: [(String, IntervalStatus)] = [
            ("work start", status(0, work: true, rep: 1, seconds: 60, meters: nil, progress: 0)),
            ("work middle", status(4, work: true, rep: 3, seconds: 42, meters: nil, progress: 0.3)),
            ("work end", status(4, work: true, rep: 3, seconds: 0, meters: nil, progress: 1)),
            ("rest start", status(5, work: false, rep: 3, seconds: 60, meters: nil, progress: 0)),
            ("rest middle", status(5, work: false, rep: 3, seconds: 30, meters: nil, progress: 0.5)),
            ("rest countdown", status(5, work: false, rep: 3, seconds: 2, meters: nil, progress: 58.0 / 60,
                                      countdown: 2)),
            ("last work", status(14, work: true, rep: 8, seconds: 12, meters: nil, progress: 0.8)),
            ("distance work", status(2, work: true, rep: 2, seconds: nil, meters: 180, progress: 0.64, reps: 6)),
            ("distance rest", status(3, work: false, rep: 2, seconds: 90, meters: nil, progress: 0, reps: 6)),
        ]
        for (name, interval) in phases {
            for hero in [LiveMetric.time, .distance] {
                let snapshot = Fixtures.intervalSnapshot(interval, level: 17)
                let content = PiPContent.make(snapshot: snapshot, hero: hero, secondary: [.time, .pace, .heartRate],
                                              cooldown: nil, ghost: nil, deviceInfo: info)
                #expect(content.level == PiPLevel(current: 17, range: 1...24))
                let count = try pointerPixels(content, scheme: .light)
                #expect(count >= 20, "\(name), hero \(hero): \(count) pointer pixels")
            }
        }
    }

    @Test func barFillTrailingCornerRoundsOnlyAtTheEnd() {
        #expect(PiPContentView.barFillTrailingRadius(width: 200, fill: 100) == 0)
        #expect(PiPContentView.barFillTrailingRadius(width: 200, fill: 195) == 0)
        #expect(PiPContentView.barFillTrailingRadius(width: 200, fill: 197) == 2)
        #expect(PiPContentView.barFillTrailingRadius(width: 200, fill: 200) == 5)
    }

    @Test func renderedFrameHasTheCanvasSizeAtScaleTwo() throws {
        let regular = try #require(PiPContentView.renderImage(Fixtures.pip(.interval), variant: .regular,
                                                              scheme: .light, scale: Self.scale))
        #expect(regular.width == 600 && regular.height == 338)
        let phone = try #require(PiPContentView.renderImage(Fixtures.pip(.interval), variant: .phone,
                                                            scheme: .dark, scale: Self.scale))
        #expect(phone.width == 400 && phone.height == 226)
        let wide = try #require(PiPContentView.renderImage(Fixtures.pip(.interval), variant: .wide,
                                                           scheme: .dark, scale: Self.scale))
        #expect(wide.width == 1200 && wide.height == 200)
    }

    /// Pointer pixels of a frame rendered like `PiPController.render` (shared probe, S11a F1).
    private func pointerPixels(_ content: PiPContent, scheme: ColorScheme) throws -> Int {
        let image = try #require(PiPContentView.renderImage(content, variant: .regular, scheme: scheme,
                                                            scale: Self.scale))
        return try #require(PiPPointerProbe.pointerPixels(in: image, level: content.level, scale: Self.scale,
                                                          scheme: scheme))
    }
}
#endif
