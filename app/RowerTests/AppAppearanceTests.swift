import SwiftUI
import Testing
@testable import Rower

/// App and PiP appearance (UC-32 AC6, UC-29 AC9c, S11c Decisions 12, 13).
struct AppAppearanceTests {
    @Test func defaultsOnAFreshDefaultsSuite() {
        let defaults = UserDefaults(suiteName: "AppAppearanceTests.fresh")!
        defaults.removePersistentDomain(forName: "AppAppearanceTests.fresh")
        #expect(AppAppearance(stored: defaults.string(forKey: AppAppearance.key)) == .system)
        #expect(PiPAppearance(stored: defaults.string(forKey: PiPAppearance.key)) == .dark)
        #expect(AppAppearance(stored: "bogus") == .system)
        #expect(PiPAppearance(stored: "bogus") == .dark)
    }

    @Test func overviewValueText() {
        #expect(SettingsSummary.display(.system) == "System")
        #expect(SettingsSummary.display(.light) == "Light")
        #expect(SettingsSummary.display(.dark) == "Dark")
    }

    @Test func appColorScheme() {
        #expect(AppAppearance.system.colorScheme == nil)
        #expect(AppAppearance.light.colorScheme == .light)
        #expect(AppAppearance.dark.colorScheme == .dark)
    }

    @Test func pipSchemeResolution() {
        for system in [ColorScheme.dark, .light] {
            #expect(PiPAppearance.dark.scheme(app: .system, system: system) == .dark)
            #expect(PiPAppearance.dark.scheme(app: .light, system: system) == .dark)
            #expect(PiPAppearance.light.scheme(app: .dark, system: system) == .light)
            #expect(PiPAppearance.light.scheme(app: .system, system: system) == .light)
            #expect(PiPAppearance.likeApp.scheme(app: .light, system: system) == .light)
            #expect(PiPAppearance.likeApp.scheme(app: .dark, system: system) == .dark)
        }
        #expect(PiPAppearance.likeApp.scheme(app: .system, system: .dark) == .dark)
        #expect(PiPAppearance.likeApp.scheme(app: .system, system: .light) == .light)
    }
}
