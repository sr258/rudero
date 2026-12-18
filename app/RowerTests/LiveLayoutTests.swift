import SwiftUI
import Testing
@testable import Rower

/// Row order of the live screen (S09c Decision 21) and the flat rail panel.
@MainActor struct LiveRowsTests {
    @Test func fullAndCompactPutProgressBelowTheHero() {
        for layout in [LiveView.Layout.full, .compact] {
            #expect(LiveLayout.rows(for: layout, hasProgress: true) == [.status, .hero, .progress, .metrics, .controls])
            #expect(LiveLayout.rows(for: layout, hasProgress: false) == [.status, .hero, .metrics, .controls])
        }
    }

    @Test func railsKeepControlsInTheRails() {
        #expect(LiveLayout.rows(for: .rails, hasProgress: true) == [.status, .hero, .metrics, .progress])
        #expect(LiveLayout.rows(for: .rails, hasProgress: false) == [.status, .hero, .metrics])
    }

    /// The rail panel is a flat system colour, not a material or gradient, and the rails sit inside it.
    @Test func railPanelIsAFlatSystemColour() {
        #if os(macOS)
        #expect(LiveView.railsPanel == Color(nsColor: .controlBackgroundColor))
        #else
        #expect(LiveView.railsPanel == Color(.secondarySystemBackground))
        #endif
        #expect(LiveView.railInset == 16)
    }

    @Test func layoutThresholdsAreUnchanged() {
        #expect(LiveView.layout(for: CGSize(width: 320, height: 480)) == .compact)
        #expect(LiveView.layout(for: CGSize(width: 667, height: 375)) == .rails)
        #expect(LiveView.layout(for: CGSize(width: 820, height: 1_180)) == .full)
    }
}

#if DEBUG
/// − / + during a race against a saved workout (UC-14 AC5).
@MainActor struct LiveLevelLockTests {
    @Test func lockedRaceDisablesBothButtons() {
        let model = Fixtures.raceLockedLive()
        #expect(model.levelLocked)
        #expect(!model.canLevelDown)
        #expect(!model.canLevelUp)
    }

    @Test func unlockedLevelUsesTheRange() {
        let model = Fixtures.live(Fixtures.snapshot(level: 10))
        #expect(!model.levelLocked)
        #expect(model.canLevelDown)
        #expect(model.canLevelUp)
    }
}
#endif
