import RowerKit
import SwiftUI
import Testing
@testable import Rower

@MainActor
struct PiPLayoutVariantTests {
    @Test func variantFollowsDeviceAndFormat() {
        #expect(PiPLayoutVariant.variant(isPhone: true, format: .standard) == .phone)
        #expect(PiPLayoutVariant.variant(isPhone: false, format: .standard) == .regular)
        // The iPhone ignores the wide format (UC-29 AC9d).
        #expect(PiPLayoutVariant.variant(isPhone: true, format: .wide) == .phone)
        #expect(PiPLayoutVariant.variant(isPhone: false, format: .wide) == .wide)
    }

    @Test func formatDefaultsAndRow() {
        #expect(PiPFormat(stored: nil) == .standard)
        #expect(PiPFormat(stored: "bogus") == .standard)
        #expect(PiPFormat(stored: "wide") == .wide)
        #expect(PiPFormat.key == "pip.format")
        #expect(PiPFormat.isOffered(isPad: true))
        #expect(!PiPFormat.isOffered(isPad: false))
    }

    @Test func formatDefaultOnFreshDefaults() throws {
        let suite = "PiPFormatTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(PiPFormat(stored: defaults.string(forKey: PiPFormat.key)) == .standard)
    }

    @Test func sizes() {
        #expect(PiPContentView.size(.regular) == CGSize(width: 300, height: 169))
        #expect(PiPContentView.size(.phone) == CGSize(width: 200, height: 113))
        #expect(PiPContentView.size(.wide) == CGSize(width: 600, height: 100))
        #expect(PiPContentView.size(.wide).width / PiPContentView.size(.wide).height == 6)
        #expect(PiPContentView.size() == PiPContentView.size(.regular))
    }

    @Test func badgeLevelPerMode() {
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.running)) != nil)
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.justRow)) != nil)
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.cooldown)) != nil)
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.paused)) == nil)
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.manual)) == nil)
        #expect(PiPContentView.phoneBadgeLevel(Fixtures.pip(.targetReached)) == nil)
    }

    @Test func barLinePerMode() {
        #expect(PiPContentView.phoneShowsBarLine(Fixtures.pip(.running)))
        #expect(PiPContentView.phoneShowsBarLine(Fixtures.pip(.interval)))
        #expect(PiPContentView.phoneShowsBarLine(Fixtures.pip(.program)))
        #expect(PiPContentView.phoneShowsBarLine(Fixtures.pip(.ghost)))
        #expect(!PiPContentView.phoneShowsBarLine(Fixtures.pip(.justRow)))
        #expect(!PiPContentView.phoneShowsBarLine(Fixtures.pip(.paused)))
        #expect(!PiPContentView.phoneShowsBarLine(Fixtures.pip(.cooldown)))
        #expect(!PiPContentView.phoneShowsBarLine(Fixtures.pip(.targetReached)))
    }

    /// Draft A: the bar keeps one text: remaining (target), phase (interval), lead/deficit (ghost).
    @Test func phoneBarTextPerKind() throws {
        let target = try #require(Fixtures.pip(.running).progress)
        #expect(target.trailing != nil)
        #expect(PiPContentView.phoneBarText(target) == target.trailing)
        let interval = try #require(Fixtures.pip(.interval).progress)
        #expect(PiPContentView.phoneBarText(interval) == interval.leading)
        let ghost = try #require(Fixtures.pip(.ghost).progress)
        #expect(PiPContentView.phoneBarText(ghost) == ghost.trailing)
        let noTrailing = PiPProgress(fraction: 0.5, leading: "", trailing: nil, tint: .normal)
        #expect(PiPContentView.phoneBarText(noTrailing) == "")
        let ahead = PiPProgress(fraction: 0.5, leading: "2,000 m", trailing: "+12 m ahead", tint: .ahead)
        #expect(PiPContentView.phoneBarText(ahead) == "+12 m ahead")
    }

    @Test func phoneShowsTwoSecondaryValues() {
        let content = Fixtures.pip(.running)
        #expect(content.secondary.count == 3)
        #expect(PiPContentView.shownSecondary(content, variant: .phone) == Array(content.secondary.prefix(2)))
        #expect(PiPContentView.shownSecondary(content, variant: .regular) == content.secondary)
        #expect(PiPContentView.shownSecondary(content, variant: .wide) == content.secondary)
    }

    @Test func slotTitles() {
        typealias V = LiveDisplaySettingsView
        #expect(V.slotTitle(index: 0, variant: .phone) == .value1PiP)
        #expect(V.slotTitle(index: 1, variant: .phone) == .value2PiP)
        #expect(V.slotTitle(index: 2, variant: .phone) == .value3Compact)
        #expect(V.slotTitle(index: 2, variant: .regular) == .value3PiP)
        #expect(V.slotTitle(index: 2, variant: .wide) == .value3PiP)
        #expect(V.slotTitle(index: 0, variant: nil) == .compact1)
        #expect(V.slotTitle(index: 2, variant: nil) == .compact3)
    }

    @Test func settingsEqualityIncludesVariant() {
        var a = LiveDisplaySettingsView(hero: .distance, compactSecondary: [], showsCompactSlots: false)
        var b = a
        a.pipVariant = .phone
        b.pipVariant = .regular
        #expect(a != b)
    }

    @Test func settingsEqualityIncludesFormat() {
        var a = LiveDisplaySettingsView(hero: .distance, compactSecondary: [], showsCompactSlots: false,
                                        pipFormatOffered: true)
        let b = a
        a.pipFormat = .wide
        #expect(a != b)
    }

    /// The wide strip's level track fills the height between the 10 pt margins; the content keeps clear of it.
    @Test func wideLevelBarMetrics() {
        let wide = PiPContentView.LevelBarMetrics.wide
        #expect(wide.trackWidth == 8)
        #expect(wide.trackHeight == 80)
        #expect(PiPContentView.wideLevelInset == 14 + wide.column + 8)
    }
}
