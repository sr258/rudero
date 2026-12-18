import RowerKit
import Testing
@testable import Rower

/// The values on the right of the Settings overview rows (UC-32 AC2, S11b Decision 4).
struct SettingsSummaryTests {
    @Test func profileShowsTheSetParts() {
        // Fixtures.profile: born 1980, 82 kg; in 2026 the age is 46 and the automatic HRmax 176.
        let profile = Profile(birthYear: 1980, weightKg: 82, restingHR: 58, sex: .male)
        #expect(SettingsSummary.profile(profile, unit: .kg, year: 2026) == "46 y · 82 kg · HRmax 176")
        #expect(SettingsSummary.profile(profile, unit: .lb, year: 2026) == "46 y · 181 lb · HRmax 176")
    }

    @Test func profileUsesTheManualMaximumHeartRate() {
        let profile = Profile(birthYear: 1980, weightKg: 80, maxHROverride: 177)
        #expect(SettingsSummary.profile(profile, unit: .kg, year: 2025) == "45 y · 80 kg · HRmax 177")
        #expect(SettingsSummary.profile(Profile(maxHROverride: 180), unit: .kg, year: 2025) == "HRmax 180")
    }

    @Test func profileWithoutAgeShowsOnlyTheWeight() {
        #expect(SettingsSummary.profile(Profile(weightKg: 70.4), unit: .kg, year: 2025) == "70 kg")
    }

    @Test func emptyProfileIsNotSet() {
        #expect(SettingsSummary.profile(Profile(), unit: .kg, year: 2025) == "Not set")
        // Sex and resting heart rate alone are not in the summary.
        #expect(SettingsSummary.profile(Profile(restingHR: 55, sex: .female), unit: .kg, year: 2025) == "Not set")
    }

    @Test func weeklyGoal() {
        #expect(SettingsSummary.weeklyGoal(nil) == "Off")
        #expect(SettingsSummary.weeklyGoal(.distance(km: 20)) == "20 km")
        #expect(SettingsSummary.weeklyGoal(.time(minutes: 120)) == "120 min")
    }

    @Test func workout() {
        #expect(SettingsSummary.workout(autoPause: true) == "Auto-pause")
        #expect(SettingsSummary.workout(autoPause: false) == "Off")
    }

    @Test func sounds() {
        #expect(SettingsSummary.sounds(phaseSound: true, voice: true) == "On")
        #expect(SettingsSummary.sounds(phaseSound: true, voice: false) == "Sounds only")
        #expect(SettingsSummary.sounds(phaseSound: false, voice: true) == "Voice only")
        #expect(SettingsSummary.sounds(phaseSound: false, voice: false) == "Off")
    }

    @Test func rower() {
        #expect(SettingsSummary.rower(isDemo: true, rememberedName: "Cardiofit R40") == "Demo")
        #expect(SettingsSummary.rower(isDemo: false, rememberedName: "Cardiofit R40") == "Cardiofit R40")
        #expect(SettingsSummary.rower(isDemo: false, rememberedName: nil) == "None")
    }

    @Test func strap() {
        let name = "Polar H10"
        #expect(SettingsSummary.strap(name: nil, state: .connected, heartRate: 120) == "None")
        #expect(SettingsSummary.strap(name: name, state: .connected, heartRate: 132) == "132 bpm")
        #expect(SettingsSummary.strap(name: name, state: .connected, heartRate: nil) == "Connected")
        #expect(SettingsSummary.strap(name: name, state: .connecting, heartRate: nil) == "Connecting…")
        #expect(SettingsSummary.strap(name: name, state: .none, heartRate: nil) == "Connecting…")
        for state in [StrapState.bluetoothOff, .unauthorized, .unavailable] {
            #expect(SettingsSummary.strap(name: name, state: state, heartRate: nil) == "Not connected")
        }
    }

    @Test func health() {
        #expect(SettingsSummary.health(.on) == "On")
        #expect(SettingsSummary.health(.off) == "Off")
        #expect(SettingsSummary.health(.denied) == "Off")
    }

    @Test func iCloud() {
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .available, isOn: false)) == "Off")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .noAccount, isOn: false)) == "Off")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .available, isOn: true)) == "On")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .unknown, isOn: true)) == "On")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .noAccount, isOn: true)) == "Paused")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .unsupportedBuild, isOn: true)) == "Paused")
        #expect(SettingsSummary.iCloud(ICloudSettingsState(account: .available, isOn: true, launchError: true)) == "Paused")
    }

    /// A fresh install: "Not set", "Off", "None" (UC-32 AC2).
    @Test @MainActor func freshInstallValues() {
        let fresh = SettingsPageBuilder()
        #expect(SettingsSummary.profile(fresh.profile, unit: fresh.weightUnit, year: fresh.year) == "Not set")
        #expect(SettingsSummary.weeklyGoal(fresh.weeklyGoal) == "Off")
        #expect(SettingsSummary.rower(isDemo: fresh.isDemo, rememberedName: fresh.rememberedRowerName) == "None")
        #expect(SettingsSummary.strap(name: fresh.strapName, state: fresh.strapState,
                                      heartRate: fresh.strapHeartRate) == "None")
        #expect(SettingsSummary.iCloud(fresh.iCloud) == "Off")
        #expect(SettingsSummary.health(.off) == "Off")
    }

    #if DEBUG
    @Test func settingsRouteLaunchArgument() {
        #expect(LaunchOptions.settingsRoute("metrics") == .metrics)
        #expect(LaunchOptions.settingsRoute("iCloud") == .iCloud)
        #expect(LaunchOptions.settingsRoute("data") == .data)
        #expect(LaunchOptions.settingsRoute("other") == nil)
        #expect(LaunchOptions.settingsRoute(nil) == nil)
    }

    @Test @MainActor func settingsRouteIsAbsentWithoutLaunchArgument() {
        #expect(LaunchOptions.settingsRoute == nil)
    }
    #endif

    @Test func rowIdentifiers() {
        #expect(SettingsRoute.metrics.rowIdentifier == "settings.row.metrics")
        #expect(SettingsRoute.weeklyGoal.rowIdentifier == "settings.row.weeklyGoal")
    }
}
