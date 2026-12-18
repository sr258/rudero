import Foundation
import Testing
@testable import Rower

/// Footer and enabled rules of the iCloud section (S10 T3, UC-23 AC3, AC4) and its catalog keys.
@MainActor
struct ICloudSettingRulesTests {
    private func text(_ account: CloudAccount = .available, isOn: Bool = false, justTurnedOff: Bool = false,
                      launchError: Bool = false, uploadProblem: CloudUploadProblem? = nil,
                      isMac: Bool = false) -> String? {
        ICloudSettingRules.footer(account: account, isOn: isOn, justTurnedOff: justTurnedOff,
                                  launchError: launchError, uploadProblem: uploadProblem, isMac: isMac).map { String(localized: $0) }
    }

    private static let normal = "Syncs your workouts, intervals, programs, profile and settings with your other devices through your private iCloud."
    private static let stay = "Copies of your data stay in iCloud. You can delete them in the Settings app under Apple Account → iCloud."
    private static let stayMac = "Copies of your data stay in iCloud. You can delete them in System Settings under Apple Account → iCloud."

    @Test func normalFooterOffAndOn() {
        #expect(text() == Self.normal)
        #expect(text(isOn: true) == Self.normal)
        #expect(text(.unknown, isOn: true) == Self.normal)
    }

    @Test func noAccountFooterNamesTheSettingsApp() {
        #expect(text(.noAccount) == "Sign in to iCloud in the Settings app to sync.")
        #expect(text(.noAccount, isMac: true) == "Sign in to iCloud in System Settings to sync.")
        #expect(text(.unsupportedBuild) == "Sign in to iCloud in the Settings app to sync.")
    }

    @Test func accountGoneWhileOnIsPaused() {
        #expect(text(.noAccount, isOn: true) == "Sync is paused: no iCloud account.")
        #expect(text(.noAccount, isOn: true, isMac: true) == "Sync is paused: no iCloud account.")
    }

    @Test func launchErrorIsPausedOnlyWhileOn() {
        #expect(text(isOn: true, launchError: true) == "Sync is paused: iCloud is not available right now.")
        #expect(text(isOn: false, launchError: true) == Self.normal)
    }

    private static let fullIOS = "Your iCloud storage is full. Workouts are not uploaded until you free up space in the Settings app."
    private static let fullMac = "Your iCloud storage is full. Workouts are not uploaded until you free up space in System Settings."

    @Test func storageFullReplacesTheNormalTextWhileOn() {
        #expect(text(isOn: true, uploadProblem: .quotaExceeded) == Self.fullIOS)
        #expect(text(isOn: true, uploadProblem: .quotaExceeded, isMac: true) == Self.fullMac)
        #expect(text(.unknown, isOn: true, uploadProblem: .quotaExceeded) == Self.fullIOS)
        // Off, paused or just turned off: those texts win.
        #expect(text(isOn: false, uploadProblem: .quotaExceeded) == Self.normal)
        #expect(text(.noAccount, isOn: true, uploadProblem: .quotaExceeded) == "Sync is paused: no iCloud account.")
        #expect(text(isOn: true, launchError: true, uploadProblem: .quotaExceeded)
                == "Sync is paused: iCloud is not available right now.")
        #expect(text(justTurnedOff: true, uploadProblem: .quotaExceeded) == Self.stay)
    }

    @Test func justTurnedOffSaysCopiesStay() {
        #expect(text(justTurnedOff: true) == Self.stay)
        #expect(text(.noAccount, justTurnedOff: true) == Self.stay)
        #expect(text(justTurnedOff: true, isMac: true) == Self.stayMac)
        // Turned on again: back to the normal text.
        #expect(text(isOn: true, justTurnedOff: true) == Self.normal)
    }

    @Test func toggleEnabledRule() {
        #expect(ICloudSettingRules.isToggleEnabled(account: .available, sessionActive: false))
        #expect(ICloudSettingRules.isToggleEnabled(account: .unknown, sessionActive: false))
        #expect(!ICloudSettingRules.isToggleEnabled(account: .noAccount, sessionActive: false))
        #expect(!ICloudSettingRules.isToggleEnabled(account: .unsupportedBuild, sessionActive: false))
        #expect(!ICloudSettingRules.isToggleEnabled(account: .available, sessionActive: true))
        #expect(!ICloudSettingRules.isToggleEnabled(account: .available, sessionActive: false, busy: true))
    }

    #if DEBUG
    @Test func cloudAccountLaunchArgument() {
        #expect(LaunchOptions.cloudAccount("available")?.account == .available)
        #expect(LaunchOptions.cloudAccount("noAccount")?.forceOn == false)
        #expect(LaunchOptions.cloudAccount("paused")?.account == .noAccount)
        #expect(LaunchOptions.cloudAccount("paused")?.forceOn == true)
        #expect(LaunchOptions.cloudAccount("x") == nil)
        #expect(LaunchOptions.cloudAccount(nil) == nil)
    }
    #endif

    @Test func newKeysAreInTheCatalog() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Rower/Resources/Localizable.xcstrings")
        let catalog = try String(contentsOf: url, encoding: .utf8)
        let keys = ["iCloud", "Sync via iCloud", Self.normal, Self.stay, Self.stayMac,
                    "Sign in to iCloud in the Settings app to sync.", "Sign in to iCloud in System Settings to sync.",
                    "Sync is paused: no iCloud account.", "Sync is paused: iCloud is not available right now.",
                    Self.fullIOS, Self.fullMac,
                    "Sync Not Turned On", "Sync could not be turned on. Try again later.",
                    "Sync via iCloud?", "What is synced:", "Where:", "Turn it off:", "Turn On Sync",
                    "your saved workouts, intervals and programs, your profile and the settings that are not specific to this device.",
                    "in your private iCloud database, operated by Apple. The developer has no access to it.",
                    "at any time with this switch. Data on this device stays.",
                    "If iCloud already has a profile and settings from another device, they replace the ones on this device.",
                    "Year of birth, weight, sex and maximum heart rate are used for heart rate zones and calories. Everything is optional and stays on this device unless you turn on Sync via iCloud.",
                    "Your profile (year of birth, weight, sex, maximum and resting heart rate) and your workouts are stored on this device, and in your private iCloud only if you turn on Sync via iCloud. They are used for heart rate zones, calories and your history."]
        for key in keys { #expect(catalog.contains("\"\(key)\" : {"), "missing \(key)") }
        for old in ["Year of birth, weight, sex and maximum heart rate are used for heart rate zones and calories. Everything is optional and stays on this device.",
                    "Your profile (year of birth, weight, sex, maximum and resting heart rate) and your workouts are stored on this device only. They are used for heart rate zones, calories and your history."] {
            #expect(!catalog.contains("\"\(old)\" : {"))
        }
    }
}
