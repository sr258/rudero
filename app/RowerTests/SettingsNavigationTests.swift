import Testing
@testable import Rower

@MainActor
struct SettingsNavigationTests {
    @Test func startsOnTraining() {
        #expect(SettingsNavigation().macTab == .training)
    }

    @Test func tipNoteOpensSupport() {
        let navigation = SettingsNavigation()
        navigation.openForTipNote()
        #expect(navigation.macTab == .support)
    }

    @Test func closeResetsToTraining() {
        let navigation = SettingsNavigation()
        navigation.macTab = .devices
        navigation.reset()
        #expect(navigation.macTab == .training)
    }

    @Test func sevenTabsInOrder() {
        #expect(MacSettingsTab.allCases == [.training, .display, .profile, .devices, .iCloud, .data, .about, .support])
    }
}
