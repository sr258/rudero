import Testing
import Foundation
import RowerKit
@testable import Rower

struct LiveMetricTests {
    @Test func timeFormat() {
        #expect(LiveMetric.formatTime(.zero) == "0:00")
        #expect(LiveMetric.formatTime(.seconds(754)) == "12:34")
        #expect(LiveMetric.formatTime(.seconds(3_599)) == "59:59")
        #expect(LiveMetric.formatTime(.seconds(3_600)) == "1:00:00")
        #expect(LiveMetric.formatTime(.seconds(2 * 3_600 + 15 * 60 + 30)) == "2:15:30")
    }

    @Test func paceFormat() {
        #expect(LiveMetric.formatPace(.seconds(125)) == "2:05")
        #expect(LiveMetric.formatPace(nil) == "--:--")
    }

    @Test func countGroupsByLocale() {
        #expect(LiveMetric.formatCount(42_195, locale: Locale(identifier: "en_US")) == "42,195")
        #expect(LiveMetric.formatCount(999, locale: Locale(identifier: "en_US")) == "999")
        #expect(LiveMetric.formatCount(1_234, locale: Locale(identifier: "de_DE")) == "1.234")
    }

    @Test func optionalFormat() {
        #expect(LiveMetric.formatOptional(nil) == "--")
        #expect(LiveMetric.formatOptional(132, locale: Locale(identifier: "en_US")) == "132")
    }

    @Test @MainActor func targetBarTexts() {
        let distance = Fixtures.snapshot(elapsed: .seconds(300), distance: 1_240, target: .distance(meters: 2_000),
                                         progress: 0.62, remaining: 760)
        #expect(TargetBars.remainingValue(distance) == "760 m")
        #expect(TargetBars.doneText(distance) == "\(LiveMetric.formatCount(1_240)) m")
        let time = Fixtures.snapshot(elapsed: .seconds(480), target: .time(seconds: 1_200), progress: 0.4, remaining: 720)
        #expect(TargetBars.remainingValue(time) == "12:00")
        #expect(TargetBars.doneText(time) == "8:00")
        let calories = Fixtures.snapshot(calories: 96, target: .calories(200), progress: 0.48, remaining: 104)
        #expect(TargetBars.remainingValue(calories) == "104 kcal")
        #expect(TargetBars.doneText(calories) == "96 kcal")
        #expect(TargetBars.remainingValue(Fixtures.snapshot()) == nil)
        let status = Fixtures.ghostStatus(lead: 12, own: 0.62, ghost: 0.5)
        #expect(TargetBars.ownText(snapshot: distance) == "\(LiveMetric.formatCount(1_240)) m")
        #expect(TargetBars.metersText(status.ghostMeters) == "\(LiveMetric.formatCount(1_000)) m")
    }

    @Test @MainActor func remainingTextPerTargetType() {
        #expect(LiveView.remainingText(1_046, target: .time(seconds: 1_800)) == "17:26")
        #expect(LiveView.remainingText(0, target: .time(seconds: 60)) == "0:00")
        #expect(LiveView.remainingText(1_200, target: .distance(meters: 2_000)) == LiveMetric.formatCount(1_200))
        #expect(LiveView.remainingText(688, target: .strokes(1_000)) == "688")
    }

    @Test func compactSlotsKeepSelection() {
        #expect(LiveMetric.compactSlots(hero: .distance, selection: [.time, .pace, .heartRate]) == [.time, .pace, .heartRate])
    }

    @Test func compactSlotsNeverRepeatHero() {
        // Hero equals slot 1: slot 1 takes the next metric after .time that is not shown (.distance).
        let slots = LiveMetric.compactSlots(hero: .time, selection: [.time, .pace, .heartRate])
        #expect(slots == [.distance, .pace, .heartRate])
    }

    @Test func compactSlotsNeverRepeatEachOther() {
        let slots = LiveMetric.compactSlots(hero: .distance, selection: [.pace, .pace, .heartRate])
        #expect(slots == [.pace, .strokeRate, .heartRate])
        #expect(Set(slots).count == 3)
    }

    @Test func compactSlotsWrapAround() {
        let slots = LiveMetric.compactSlots(hero: .heartRate, selection: [.heartRate, .heartRate, .heartRate])
        #expect(slots == [.time, .distance, .pace])
    }
}

/// Live layout choice (S09 C9, NFR-23): compact below 500 pt width, rails below 500 pt height.
@MainActor
struct LiveLayoutTests {
    @Test func layoutForSize() {
        #expect(LiveView.layout(for: CGSize(width: 320, height: 480)) == .compact)
        #expect(LiveView.layout(for: CGSize(width: 402, height: 874)) == .compact)
        #expect(LiveView.layout(for: CGSize(width: 667, height: 375)) == .rails)
        #expect(LiveView.layout(for: CGSize(width: 750, height: 381)) == .rails)
        #expect(LiveView.layout(for: CGSize(width: 499, height: 375)) == .compact)
        #expect(LiveView.layout(for: CGSize(width: 507, height: 748)) == .full)
        #expect(LiveView.layout(for: CGSize(width: 1180, height: 820)) == .full)
    }

    /// Rowing controls of the rails are at least 15 mm with 3 mm gaps (NFR-22).
    @Test func railSizes() {
        #expect(LiveView.railWidth >= 96)
        #expect(LiveView.rowingControl >= 96)
        #expect(LiveView.railGap >= 20)
    }

    /// Compact layout (iPhone portrait): the 15 mm level row (− value +, 20 pt apart) and End beside
    /// the main button fit the narrowest width, 320 pt less 2 x 16 pt margin, so only the height
    /// decides between the 15 mm block and the 60 pt fallback (NFR-07, NFR-22, UC-26).
    @Test func compactRowingControlsFit320() {
        let available: CGFloat = 320 - 2 * 16
        // "24" in the 44 pt rounded level font is about 52 pt wide.
        #expect(LiveView.compactLevelRowWidth(valueWidth: 52) <= available)
        // The main button keeps at least 15 mm beside End.
        #expect(available - LiveView.compactEndWidth - LiveView.railGap >= LiveView.rowingControl)
        #expect(LiveView.compactEndWidth >= LiveView.rowingControl)
    }

    /// Full layout (iPad, Mac): End sits beside Pause in one row with the level when it fits, in a
    /// second row on narrow full widths; all 15 mm and 20 pt apart (S09 review, NFR-22).
    @Test func fullControlsPlacement() {
        #expect(LiveView.fullControls(width: 1180, motorised: true) == .oneRow)
        #expect(LiveView.fullControls(width: 820, motorised: true) == .oneRow)
        #expect(LiveView.fullControls(width: 507, motorised: true) == .twoRows)
        #expect(LiveView.fullControls(width: 507, motorised: false) == .oneRow)
        // The one-row variant fits its width: level 96 + 60 + 96, End, main button, 20 pt gaps.
        let needed = 2 * LiveView.rowingControl + 60 + LiveView.fullEndWidth + LiveView.fullMainMinWidth
            + 5 * LiveView.railGap
        #expect(LiveView.fullControls(width: needed + 32, motorised: true) == .oneRow)
        #expect(LiveView.fullControls(width: needed + 31, motorised: true) == .twoRows)
        #expect(LiveView.fullEndWidth >= LiveView.rowingControl && LiveView.fullMainMinWidth >= LiveView.rowingControl)
    }
}
