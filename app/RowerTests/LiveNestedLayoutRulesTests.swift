import SwiftUI
import Testing
@testable import Rower

/// Width rules that replaced `ViewThatFits` nested in the candidates of the live layouts' own
/// `ViewThatFits` (S09e F1: stack overflow like the S09d Home crash).
@MainActor struct LiveNestedLayoutRulesTests {
    @Test func topRowIsBalancedFrom360() {
        #expect(!LiveView.balancedTopRow(width: 320))
        #expect(LiveView.balancedTopRow(width: 360))
        #expect(LiveView.balancedTopRow(width: 390))
    }

    @Test func smallMainButtonShowsTitleFrom360() {
        #expect(!LiveView.smallMainButtonShowsTitle(width: 320))
        #expect(LiveView.smallMainButtonShowsTitle(width: 390))
    }

    @Test func cooldownCaptionIsLongFrom360() {
        #expect(!CooldownView.longLevelCaption(width: 320))
        #expect(CooldownView.longLevelCaption(width: 390))
    }
}
