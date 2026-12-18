import Foundation
import Testing
@testable import Rower

/// S11 T5: rules of the Picture in Picture section of the Display sheet (UC-29 AC4).
struct LiveDisplayRulesTests {
    typealias View = LiveDisplaySettingsView

    @Test func slotPickersWithPiPAreAlwaysThree() {
        for (shows, count) in [(false, 0), (true, 2), (true, 3)] {
            #expect(View.slotPickerCount(pipSupported: true, showsCompactSlots: shows, compactSlotCount: count) == 3)
        }
    }

    @Test func slotPickersWithoutPiPFollowTheLayout() {
        #expect(View.slotPickerCount(pipSupported: false, showsCompactSlots: false, compactSlotCount: 0) == 0)
        #expect(View.slotPickerCount(pipSupported: false, showsCompactSlots: false, compactSlotCount: 3) == 0)
        #expect(View.slotPickerCount(pipSupported: false, showsCompactSlots: true, compactSlotCount: 2) == 2)
        #expect(View.slotPickerCount(pipSupported: false, showsCompactSlots: true, compactSlotCount: 3) == 3)
        #expect(View.slotPickerCount(pipSupported: false, showsCompactSlots: true, compactSlotCount: 5) == 3)
    }

    @Test func switchDisabledOnlyWhenNeitherPossibleNorActive() {
        #expect(View.pipSwitchDisabled(possible: false, active: false))
        #expect(!View.pipSwitchDisabled(possible: true, active: false))
        #expect(!View.pipSwitchDisabled(possible: false, active: true))
        #expect(!View.pipSwitchDisabled(possible: true, active: true))
    }

    @Test func footerChoice() {
        #expect(View.pipFooter(startFailed: false, possible: true, active: false) == .normal)
        #expect(View.pipFooter(startFailed: false, possible: false, active: true) == .normal)
        #expect(View.pipFooter(startFailed: false, possible: false, active: false) == .unavailable)
        #expect(View.pipFooter(startFailed: true, possible: true, active: false) == .failed)
        #expect(View.pipFooter(startFailed: true, possible: false, active: false) == .failed)
    }

    @Test func autoStartDefaultsToOn() {
        #expect(PiPPlayback.autoStart(stored: nil))
        #expect(!PiPPlayback.autoStart(stored: false))
        #expect(PiPPlayback.autoStartKey == "live.pipAutoStart")
    }

    @Test func equatableSeesPiPChanges() {
        let base = View(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false)
        var other = base
        #expect(base == other)
        other.pipActive = true
        #expect(base != other)
        other = base; other.pipPossible = true
        #expect(base != other)
        other = base; other.pipAutoStart = false
        #expect(base != other)
        other = base; other.pipSupported = true
        #expect(base != other)
        other = base; other.pipStartFailed = true
        #expect(base != other)
    }
}
