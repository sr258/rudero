#if DEBUG
import CoreBluetooth
import Foundation
import RowerKit

/// Debug-only launch arguments: `-galleryState <id>` shows one gallery state full screen,
/// `-demo` starts demo mode, `-demoSession` starts demo mode and "Just row" (Decision 30).
/// S04 Decision 21: `-inMemoryStore` uses an in-memory workout store, `-saveDemoSessions`
/// stores demo sessions like real ones, `-recoverDemo` inserts an unsaved workout before the
/// launch recovery runs, `-seedWorkouts <n>` fills an empty store with generated workouts,
/// `-tab history` / `-tab row` starts on that tab, `-skipOnboarding` / `-resetOnboarding` set the
/// onboarding flag (S05). S06 Decision 30: `-demoIntervals <presetIndex>` and
/// `-demoProgram <programID>` start demo mode and begin that workout (program: 10 min, default
/// highest level). S06a Decision 11: `-developerRoute gallery` selects the Row tab and opens the
/// state gallery on its navigation stack (as the Settings button does, without the sheet).
/// S06c Decision 14: `-health <off|on|denied|unavailable|fail>` uses `FakeHealthWriter` in that state.
/// S09 C11b: `-bluetoothAuth <allowed|denied>` fakes the Bluetooth permission answer; no `CBCentralManager`
/// is created, so UI tests never see (or operate) the system Bluetooth dialog.
/// S09c Decision 8: `-cycleTabs <tab>,<tab>,<n>` switches the root tab every second through the
/// listed tabs, n rounds (the macOS History freeze repro, I-09).
/// S09e Decision 19: `-demoCooldown` starts demo mode at "Target reached" of a 100 m target
/// (end level 10), so Cool down and Finish can be tapped without rowing first.
/// S11a Decision 3: `-pipSimulateStartFailure` makes the next PiP start fail once.
/// S11b Decision 14: `-settingsRoute <route>` opens Settings on that page (`SettingsRoute` raw value).
enum LaunchOptions {
    @MainActor private static var applied = false
    @MainActor private static var storePrepared = false

    @MainActor static var inMemoryStore: Bool { has("-inMemoryStore") }

    /// `-pipSimulateStartFailure` (S11a Decision 3): the next Picture in Picture start fails once, as if
    /// AVKit had reported `failedToStartPictureInPictureWithError`.
    @MainActor static var simulatePiPStartFailure: Bool { has("-pipSimulateStartFailure") }
    @MainActor static var saveDemoSessions: Bool { has("-saveDemoSessions") }

    /// `-tab history` / `-tab row`: the tab to start on. The selected tab is `@SceneStorage` and
    /// survives relaunches, so UI tests that start on Home pass `-tab row` (S06a review).
    @MainActor static var startTab: String? { value(after: "-tab") }

    /// The tabs of `-cycleTabs` and the number of rounds through them.
    struct CycleTabs: Equatable {
        var tabs: [RootTab]
        var rounds: Int
    }

    /// `-cycleTabs statistics,history,5`: at least one known tab, then a positive round count;
    /// anything else is `nil`.
    static func cycleTabs(_ value: String?) -> CycleTabs? {
        guard let parts = value?.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }),
              parts.count >= 2, let rounds = Int(parts[parts.count - 1]), rounds > 0 else { return nil }
        let tabs = parts.dropLast().compactMap { RootTab(rawValue: $0) }
        guard tabs.count == parts.count - 1 else { return nil }
        return CycleTabs(tabs: tabs, rounds: rounds)
    }

    /// `-uiTestNoAnimations` (S09a Decision 4): UIKit-driven transitions are skipped in UI tests.
    static func uiTestNoAnimations(arguments: [String]) -> Bool {
        arguments.contains("-uiTestNoAnimations")
    }

    @MainActor static var cycleTabs: CycleTabs? { cycleTabs(value(after: "-cycleTabs")) }

    /// `-developerRoute gallery|backup` opens that screen in the Row tab at launch.
    @MainActor static var developerRoute: DeveloperRoute? { developerRoute(value(after: "-developerRoute")) }

    static func developerRoute(_ value: String?) -> DeveloperRoute? {
        switch value {
        case "gallery": .gallery
        case "backup": .backup
        default: nil
        }
    }

    /// `-settingsRoute <route>` (S11b Decision 14) opens Settings with that page pushed.
    @MainActor static var settingsRoute: SettingsRoute? { settingsRoute(value(after: "-settingsRoute")) }

    static func settingsRoute(_ value: String?) -> SettingsRoute? {
        value.flatMap(SettingsRoute.init(rawValue:))
    }

    /// `-skipOnboarding` writes the completed flag, `-resetOnboarding` removes it and the stored profile (S05 Decision 13).
    /// Call before the `DeviceManager` is created.
    @MainActor static func applyOnboardingFlags() {
        if has("-resetOnboarding") {
            // A fresh install: the profile typed in an earlier run must not be there either (S09 C11).
            for key in [ProfileKeys.onboardingCompleted, ProfileKeys.birthYear, ProfileKeys.weightKg,
                        ProfileKeys.maxHR, ProfileKeys.restingHR, ProfileKeys.weightUnit, ProfileKeys.sex, CalorieSettings.sourceKey,
                        ProfileKeys.bluetoothDeferred] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        } else if has("-skipOnboarding") {
            UserDefaults.standard.set(true, forKey: ProfileKeys.onboardingCompleted)
            // A "Later" from an earlier onboarding test must not keep Bluetooth off in this one.
            UserDefaults.standard.removeObject(forKey: ProfileKeys.bluetoothDeferred)
        }
    }

    /// `-weeklyGoal off|distance` writes a fresh goal history (empty, or Distance 20 km from the
    /// current week) and the "Show on Home" switch on, so goal UI tests start from a known state
    /// (S09 Decision 24).
    @MainActor static func applyWeeklyGoal(defaults: UserDefaults = .standard) {
        guard let mode = value(after: "-weeklyGoal") else { return }
        var history = WeeklyGoalHistory()
        if mode == "distance" { history.set(.defaultDistance, now: Date(), calendar: .current) }
        defaults.set(WeeklyGoalStorage.encode(history), forKey: WeeklyGoalStorage.historyKey)
        defaults.set(true, forKey: WeeklyGoalStorage.showOnHomeKey)
    }

    /// `-seedRecentTargets` stores three recent targets (2,000 m, 20:00, 100 kcal), so picker UI tests
    /// can open the "Recent" section.
    @MainActor static func applyRecentTargets(defaults: UserDefaults = .standard) {
        guard has("-seedRecentTargets") else { return }
        let recents = RecentTargets(items: [.distance(meters: 2_000), .time(seconds: 1_200), .calories(100)])
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: SessionController.recentTargetsKey) }
    }

    /// `-bluetoothAuth allowed|denied` as the faked permission; `nil` for anything else (real Bluetooth).
    static func fakeBluetoothAuthorization(_ value: String?) -> CBManagerAuthorization? {
        switch value {
        case "allowed": .allowedAlways
        case "denied": .denied
        default: nil
        }
    }

    /// The device manager: with faked Bluetooth for `-bluetoothAuth`, else the real one.
    @MainActor static func deviceManager() -> DeviceManager {
        if let fake = fakeBluetoothAuthorization(value(after: "-bluetoothAuth")) {
            return DeviceManager(fakeAuthorization: fake)
        }
        return DeviceManager()
    }

    /// `-cloudAccount available|noAccount|paused` fakes the iCloud account of the Settings section
    /// (S10 Decision 16); `paused` is no account with sync on. The store stays local.
    @MainActor static var cloudAccount: (account: CloudAccount, forceOn: Bool)? {
        cloudAccount(value(after: "-cloudAccount"))
    }

    static func cloudAccount(_ value: String?) -> (account: CloudAccount, forceOn: Bool)? {
        switch value {
        case "available": (.available, false)
        case "noAccount": (.noAccount, false)
        case "paused": (.noAccount, true)
        default: nil
        }
    }

    /// `-tipNote` shows the one-time tip note on Home at launch (S10 Decision 15).
    @MainActor static var tipNote: Bool { has("-tipNote") }

    /// `-tipStore fake` uses the fake App Store client with three tips (S10 Decision 14); `nil` otherwise.
    @MainActor static func tipStoreClient() -> TipStoreClient? {
        value(after: "-tipStore") == "fake" ? FakeTipStoreClient() : nil
    }

    /// `-health <off|on|denied|unavailable|fail>`: a fake Health writer in that state, with the setting
    /// key written to match (S06c Decision 14). `nil` without the argument (real writer). `off` and `fail`
    /// also clear the one-time earlier-workouts offer, so a run that stopped after the offer cannot hide
    /// it from the next run on the same simulator.
    @MainActor static func healthWriter(defaults: UserDefaults = .standard) -> HealthWriter? {
        healthWriter(value(after: "-health"), defaults: defaults)
    }

    @MainActor static func healthWriter(_ value: String?, defaults: UserDefaults) -> HealthWriter? {
        let writer: FakeHealthWriter
        switch value {
        case "off":
            writer = FakeHealthWriter(status: .notDetermined)
            defaults.set(false, forKey: HealthSync.enabledKey)
            defaults.removeObject(forKey: HealthSync.backfillOfferedKey)
        case "on":
            writer = FakeHealthWriter(status: .authorized)
            defaults.set(true, forKey: HealthSync.enabledKey)
        case "denied":
            writer = FakeHealthWriter(status: .denied, authorizationResult: .denied)
            defaults.set(true, forKey: HealthSync.enabledKey)
        case "fail":
            writer = FakeHealthWriter(status: .notDetermined)
            writer.error = FakeHealthWriter.FakeError()
            defaults.set(false, forKey: HealthSync.enabledKey)
            defaults.removeObject(forKey: HealthSync.backfillOfferedKey)
        case "unavailable":
            writer = FakeHealthWriter(isAvailable: false)
        default:
            return nil
        }
        return writer
    }

    /// Applies `-seedWorkouts <n>` and `-recoverDemo` once per launch.
    @MainActor static func prepareStoreOnce(_ store: WorkoutStore) async {
        guard !storePrepared else { return }
        storePrepared = true
        if let count = value(after: "-seedWorkouts").flatMap({ Int($0) }), count > 0,
           await store.savedSummaries(filter: .all).isEmpty {
            let bulk = await Task.detached { DemoWorkoutGenerator.bulk(count: count, now: Date()) }.value
            await store.insert(bulk: bulk)
        }
        guard has("-recoverDemo") else { return }
        let example = await Task.detached { () -> (WorkoutSummary, Data?)? in
            guard let example = DemoWorkoutGenerator.examples(now: Date()).first else { return nil }
            return (example.summary, try? WorkoutSampleCodec.encode(example.samples))
        }.value
        guard let (example, data) = example else { return }
        var summary = example
        summary.id = UUID()
        summary.startDate = Date().addingTimeInterval(-Workout.seconds(summary.elapsed) - 60)
        await store.checkpoint(summary: summary, samplesData: data, status: .recording)
    }

    /// Applies `-demo` / `-demoSession` once per launch (not again for a second window).
    @MainActor static func applyOnce(deviceManager: DeviceManager, sessionController: SessionController) {
        guard !applied else { return }
        applied = true
        let intervals = value(after: "-demoIntervals").flatMap(Int.init)
            .flatMap { IntervalWorkout.presets.indices.contains($0) ? IntervalWorkout.presets[$0] : nil }
        let program = value(after: "-demoProgram").flatMap(Int.init)
            .flatMap { id in ResistanceProgram.classic.first { $0.id == id } }
        if has("-demo") || has("-demoSession") || has("-demoCooldown") || intervals != nil || program != nil {
            deviceManager.startDemo()
        }
        if has("-demoCooldown") {
            sessionController.beginAtTargetReached()
        } else if has("-demoSession") {
            sessionController.begin(target: nil)
        } else if let intervals {
            sessionController.begin(target: .intervals(intervals))
        } else if let program {
            let range = deviceManager.device.effectiveInfo.levelRange
            sessionController.begin(target: .program(ProgramRun(
                programID: program.id, minutes: 10, peakLevel: ResistanceProgram.defaultPeak(range: range))))
        }
    }

    /// The gallery state to show full screen instead of the app. Resolved once: the scene body runs
    /// again on every scene phase change, and building the catalog creates every state (S09 C8).
    @MainActor static let galleryState: GalleryState? = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-galleryState"), index + 1 < args.count else { return nil }
        return GalleryCatalog.all.first { $0.id == args[index + 1] }
    }()

    private static func value(after argument: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: argument), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private static func has(_ argument: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }
}
#endif
