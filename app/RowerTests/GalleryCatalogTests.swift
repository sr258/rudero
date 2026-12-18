#if DEBUG
import Testing
import SwiftUI
@testable import Rower

@MainActor
struct GalleryCatalogTests {
    @Test func idsAreUnique() {
        let ids = GalleryCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func everyStateMakesAView() {
        for state in GalleryCatalog.all {
            _ = state.make()
        }
    }

    /// Regression (S01 F1): a gallery state that brings its own NavigationStack
    /// nests it inside the gallery's stack, which broke navigation and crashed.
    @Test func noStateNestsANavigationStack() {
        for state in GalleryCatalog.all {
            var description = ""
            dump(state.make(), to: &description)
            #expect(!description.contains("NavigationStack"), "\(state.id)")
        }
        // Sanity check that the dump sees through AnyView.
        var settings = ""
        dump(GalleryCatalog.all.first { $0.id == "settings.autoPauseOff" }?.make(), to: &settings)
        #expect(settings.contains("WorkoutSettingsSections"))
    }

    /// The iPad-only wide PiP strip (600 pt) is not snapshotted in iPhone portrait or 320 pt frames.
    @Test func widePiPStatesSkipNarrowSnapshotFrames() {
        let wide = GalleryCatalog.all.filter { $0.id.hasPrefix("pip.wide.") }
        #expect(wide.count == 11)
        #expect(wide.allSatisfy { $0.minSnapshotWidth == 600 })
        #expect(GalleryCatalog.all.filter { $0.minSnapshotWidth > 0 }.count == wide.count)
    }

    @Test func containsExpectedStates() {
        let all = GalleryCatalog.all
        #expect(all.filter { $0.screen == "Home" }.count == 32)
        #expect(all.filter { $0.screen == "Settings" }.count == 63)
        #expect(all.filter { $0.screen == "Apple Health" }.count == 2)
        #expect(all.filter { $0.screen == "Strap picker" }.count == 3)
        #expect(all.filter { $0.screen == "Onboarding" }.count == 10)
        #expect(all.filter { $0.screen == "Target picker" }.count == 20)
        #expect(all.filter { $0.screen == "Rower debug" }.count == 4)
        #expect(all.filter { $0.screen == "Intervals" }.count == 5)
        #expect(all.filter { $0.screen == "Programs" }.count == 3)
        #expect(all.filter { $0.screen == "Weekly goal" }.count == 4)
        #expect(all.filter { $0.screen == "Backup" }.count == 9)
        #expect(all.filter { $0.screen == "Support" }.count == 8)
        #expect(all.filter { $0.screen == "Picture in Picture" }.count == 37)
        #if os(iOS)
        #expect(all.filter { $0.screen == "Live" }.count == 68)
        #expect(all.filter { $0.screen == "Summary" }.count == 24)
        #expect(all.filter { $0.screen == "Live display settings" }.count == 10)
        #expect(all.filter { $0.screen == "History" }.count == 9)
        #expect(all.filter { $0.screen == "Workout detail" }.count == 20)
        #expect(all.filter { $0.screen == "Statistics" }.count == 11)
        #expect(all.count == 342)
        #else
        #expect(all.filter { $0.screen == "Live" }.count == 68)
        #expect(all.filter { $0.screen == "Summary" }.count == 24)
        #expect(all.filter { $0.screen == "Live display settings" }.count == 4)
        #expect(all.filter { $0.screen == "History" }.count == 9)
        #expect(all.filter { $0.screen == "Workout detail" }.count == 20)
        #expect(all.filter { $0.screen == "Statistics" }.count == 11)
        #expect(all.count == 332)
        #endif
    }
}
#endif
