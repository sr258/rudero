import RowerKit
import SwiftUI

/// The values and closures of every Settings page (S11b Decision 11): a plain struct, so the
/// gallery builds any page from fixed values. `SettingsPages` fills it from the app's state.
@MainActor struct SettingsPageBuilder {
    var profile = Profile()
    var weightUnit: WeightUnit = .kg
    /// Year used for age and zones; fixed in the gallery.
    var year = CurrentYear.value
    var onChangeProfile: (Profile) -> Void = { _ in }
    var onChangeWeightUnit: (WeightUnit) -> Void = { _ in }
    /// Remembered heart rate strap; `nil` when none is remembered (UC-03).
    var strapName: String? = nil
    var strapState: StrapState = .none
    var strapHeartRate: Int? = nil
    var onForgetStrap: () -> Void = {}
    var strapDiscovered: [DiscoveredStrap] = []
    var strapSelectedID: UUID? = nil
    var onSelectStrap: (DiscoveredStrap) -> Void = { _ in }
    var onStartStrapScan: () -> Void = {}
    var onStopStrapScan: () -> Void = {}
    var rememberedRowerName: String? = nil
    var rowerConnection: ConnectionState = .searching
    var isDemo = false
    var onForgetRower: () -> Void = {}
    var onSetDemo: (Bool) -> Void = { _ in }
    /// Whether Home offers demo mode (UC-04 AC6).
    var showDemoOnHome = true
    var onSetShowDemoOnHome: (Bool) -> Void = { _ in }
    /// Pauses the clock after 10 s without a stroke (UC-08 AC3); the session reads it when it starts.
    var autoPause = true
    var onSetAutoPause: (Bool) -> Void = { _ in }
    /// Where the live stroke rate comes from (UC-09 AC4); a running session follows within 1 s.
    var strokeRateSource: StrokeRateSource = .strokeCount
    var onSetStrokeRateSource: (StrokeRateSource) -> Void = { _ in }
    /// App appearance and the Picture in Picture appearance (UC-32 AC6); per device, saved at once.
    var appearance: AppAppearance = .system
    var onSetAppearance: (AppAppearance) -> Void = { _ in }
    var pipAppearance: PiPAppearance = .dark
    var onSetPipAppearance: (PiPAppearance) -> Void = { _ in }
    /// The PiP format (UC-29 AC9d); the row exists on the iPad only.
    var pipFormat: PiPFormat = .standard
    var onSetPipFormat: (PiPFormat) -> Void = { _ in }
    var showsPipFormat = false
    /// Phase sounds and voice during interval workouts (S06 Decision 27).
    var phaseSound = true
    var onSetPhaseSound: (Bool) -> Void = { _ in }
    var voice = true
    var onSetVoice: (Bool) -> Void = { _ in }
    /// The source calories use now (the effective one: `.console` while the profile is incomplete).
    var calorieSource: CalorieSource = .console
    var onSetCalorieSource: (CalorieSource) -> Void = { _ in }
    /// Weekly goal of the current week; `nil` = Off (UC-20).
    var weeklyGoal: WeeklyGoal? = nil
    /// False while a session is active or sync is switching.
    var canDeleteAllData = true
    /// The wipe that runs; its row shows progress and the page cannot be left.
    var deletingAllData: DataDeletion? = nil
    var onDeleteAllData: (DataDeletion) -> Void = { _ in }
    /// The gallery opens this confirmation as the Data page appears.
    var confirmsDeleteOnAppear: DataDeletion? = nil
    /// Apple Health (UC-22); row and page content hidden while `.unavailable`.
    var healthState: HealthSettingState = .unavailable
    var healthNeedsExplanation = false
    var onToggleHealth: (Bool) -> Void = { _ in }
    /// iCloud (UC-23).
    var iCloud = ICloudSettingsState()
    var onTurnOnICloud: () -> Void = {}
    var onTurnOffICloud: () -> Void = {}
    var version = AboutSettingsSections.appVersion
    /// Re-reads the Health permission and a pending offer when the overview appears.
    var onAppear: () -> Void = {}
    #if DEBUG
    /// Developer rows on the overview and backup rows on the Data page when set; nil in the gallery.
    var openDeveloper: ((DeveloperRoute) -> Void)? = nil
    #endif

    var overview: SettingsOverview {
        var overview = SettingsOverview(
            profile: profile, weightUnit: weightUnit, year: year, weeklyGoal: weeklyGoal, appearance: appearance, autoPause: autoPause,
            phaseSound: phaseSound, voice: voice, isDemo: isDemo, rememberedRowerName: rememberedRowerName,
            strapName: strapName, strapState: strapState, strapHeartRate: strapHeartRate,
            healthState: healthState, iCloud: iCloud, version: version, onAppear: onAppear)
        #if DEBUG
        overview.openDeveloper = openDeveloper
        #endif
        return overview
    }

    /// The page behind an overview row (UC-32 AC3).
    @ViewBuilder func page(_ route: SettingsRoute) -> some View {
        switch route {
        case .weeklyGoal:
            WeeklyGoalSheet(inNavigation: true)
        case .support:
            SupportScreen()
        case .strap:
            form(route) { sections(route) }
                .scansForStraps(self)
        case .data:
            form(route) { sections(route) }
                // The wipe dismisses Settings when it is done; until then the page stays.
                .navigationBarBackButtonHidden(deletingAllData != nil)
        default:
            form(route) { sections(route) }
        }
    }

    /// The sections of a page, for the iOS page and the Mac tabs (Decision 2). `header` titles the
    /// first section where the iOS page has none (Workout, Sounds & Voice, Rower, Heart rate strap).
    /// Weekly goal and Support are no sections (empty here).
    @ViewBuilder func sections(_ route: SettingsRoute, header: LocalizedStringKey? = nil) -> some View {
        switch route {
        case .profile:
            ProfileForm(style: .settings, profile: profile, weightUnit: weightUnit, year: year,
                        onChange: onChangeProfile, onChangeUnit: onChangeWeightUnit)
            HeartRateZonesSettingsSection(zones: profile.zones(in: year))
        case .weeklyGoal, .support:
            EmptyView()
        case .workout:
            WorkoutSettingsSections(autoPause: autoPause, onSetAutoPause: onSetAutoPause, header: header)
        case .sounds:
            SoundsSettingsSections(phaseSound: phaseSound, onSetPhaseSound: onSetPhaseSound,
                                   voice: voice, onSetVoice: onSetVoice, header: header)
        case .metrics:
            MetricsSettingsSections(strokeRate: strokeRateSource, onSelectStrokeRate: onSetStrokeRateSource,
                                    calorieSource: calorieSource, profile: profile, year: year,
                                    onSelectCalorieSource: onSetCalorieSource)
        case .display:
            #if os(iOS)
            DisplaySettingsSections(appearance: appearance, onSetAppearance: onSetAppearance, showsPiP: true,
                                    pipAppearance: pipAppearance, onSetPipAppearance: onSetPipAppearance,
                                    showsFormat: showsPipFormat, pipFormat: pipFormat, onSetPipFormat: onSetPipFormat)
            #else
            DisplaySettingsSections(appearance: appearance, onSetAppearance: onSetAppearance)
            #endif
        case .rower:
            RowerSettingsSections(
                rememberedName: rememberedRowerName,
                status: rememberedRowerName.map { RowerPageRules.status(connection: rowerConnection, rememberedName: $0) }
                    ?? .notConnected,
                isDemo: isDemo, onForget: onForgetRower, onSetDemo: onSetDemo,
                showDemoOnHome: showDemoOnHome, onSetShowDemoOnHome: onSetShowDemoOnHome, header: header)
        case .strap:
            StrapSettingsSections(
                name: strapName, state: strapState, heartRate: strapHeartRate, discovered: strapDiscovered,
                selectedID: strapSelectedID, onSelect: onSelectStrap, onForget: onForgetStrap, header: header)
        case .health:
            HealthSettingsSection(state: healthState, needsExplanation: healthNeedsExplanation,
                                  onToggle: onToggleHealth)
        case .iCloud:
            ICloudSettingsSection(state: iCloud, onTurnOn: onTurnOnICloud, onTurnOff: onTurnOffICloud)
        case .data:
            dataSections
        case .about:
            AboutSettingsSections(version: version)
        }
    }

    private func form(_ route: SettingsRoute, @ViewBuilder _ sections: () -> some View) -> some View {
        Form { sections() }
            .formStyle(.grouped)
            .navigationTitle(Text(route.title))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }

    private var dataSections: DataSettingsSections {
        var sections = DataSettingsSections(
            choices: DataDeletionRules.choices(account: iCloud.account, isOn: iCloud.isOn, launchError: iCloud.launchError),
            canDelete: canDeleteAllData, deleting: deletingAllData, healthAvailable: healthState != .unavailable,
            confirmsOnAppear: confirmsDeleteOnAppear, onDelete: onDeleteAllData)
        #if DEBUG
        sections.showsBackup = openDeveloper != nil
        #endif
        return sections
    }
}

extension View {
    /// Scans for straps only while the iOS strap page is shown (UC-03 AC1). The Mac Devices tab
    /// follows the selected tab instead (`MacSettingsView`).
    func scansForStraps(_ pages: SettingsPageBuilder) -> some View {
        onAppear(perform: pages.onStartStrapScan)
            .onDisappear(perform: pages.onStopStrapScan)
    }
}

/// The Settings container (S11b Decision 11, plan review M1): reads the app's environment and
/// stored settings, owns the iCloud, delete and error state, attaches the alerts that can arrive
/// after the user left a page (Decision 3), and hands a `SettingsPageBuilder` to `content`, which
/// arranges the pages (iOS: navigation stack; Mac: tabs).
struct SettingsPages<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DeviceManager.self) private var deviceManager
    @Environment(WorkoutStore.self) private var workoutStore
    @Environment(HealthSync.self) private var health: HealthSync?
    @Environment(CloudSync.self) private var cloudSync: CloudSync?
    @AppStorage(SessionController.autoPauseKey) private var autoPause = true
    @AppStorage(HomeModel.showDemoKey) private var showDemoOnHome = true
    @AppStorage(SessionController.strokeRateSourceKey) private var strokeRateSourceRaw = StrokeRateSource.strokeCount.rawValue
    @AppStorage(AppAppearance.key) private var appearanceRaw = AppAppearance.system.rawValue
    @AppStorage(PiPAppearance.key) private var pipAppearanceRaw = PiPAppearance.dark.rawValue
    @AppStorage(PiPFormat.key) private var pipFormatRaw = PiPFormat.standard.rawValue
    @AppStorage(Announcer.phaseSoundKey) private var phaseSound = true
    @AppStorage(Announcer.voiceKey) private var voice = true
    @AppStorage(WeeklyGoalStorage.historyKey) private var goalData = Data()
    @AppStorage(CalorieSettings.sourceKey) private var calorieSourceRaw = CalorieSource.estimate.rawValue
    @State private var deleteError: String?
    @State private var iCloudJustTurnedOff = false
    @State private var iCloudEnableFailed = false
    @State private var iCloudBusy = false
    /// The wipe that runs; Settings stays open and the toggle is disabled meanwhile.
    @State private var deletion: DataDeletion?
    private let stored = StoredProfile()
    private let content: (SettingsPageBuilder) -> Content
    /// Runs after a successful wipe, after `dismiss()` (Mac: closes the settings window, S11b
    /// Decision 13).
    private let afterDelete: (() -> Void)?

    /// The PiP Format row is offered on the iPad only (UC-29 AC9d).
    private static var offersPipFormat: Bool {
        #if os(iOS)
        PiPFormat.isOffered(isPad: UIDevice.current.userInterfaceIdiom == .pad)
        #else
        false
        #endif
    }

    #if DEBUG
    private let openDeveloper: ((DeveloperRoute) -> Void)?

    init(openDeveloper: ((DeveloperRoute) -> Void)? = nil, afterDelete: (() -> Void)? = nil,
         @ViewBuilder content: @escaping (SettingsPageBuilder) -> Content) {
        self.openDeveloper = openDeveloper
        self.afterDelete = afterDelete
        self.content = content
    }
    #else
    init(afterDelete: (() -> Void)? = nil, @ViewBuilder content: @escaping (SettingsPageBuilder) -> Content) {
        self.afterDelete = afterDelete
        self.content = content
    }
    #endif

    var body: some View {
        content(builder)
            .deleteFailedAlert(message: deleteError) { deleteError = nil }
            .healthBackfillAlert(count: health?.pendingBackfillCount,
                                 onBackfill: { health?.backfill(store: workoutStore) },
                                 onDecline: { health?.pendingBackfillCount = nil })
            .healthEnableFailedAlert(isPresented: health?.enableFailed ?? false,
                                     onDismiss: { health?.dismissEnableFailure() })
            .iCloudEnableFailedAlert(isPresented: iCloudEnableFailed, onDismiss: { iCloudEnableFailed = false })
    }

    /// The delete actions (UC-24 AC1, S05 Decision 20, S10 F3). The Settings `onDismiss` then
    /// shows onboarding because the flag is gone.
    private func deleteAllData(_ kind: DataDeletion) {
        guard deletion == nil else { return }
        deletion = kind
        Task {
            defer { deletion = nil }
            do {
                try await SettingsView.deleteAllData(
                    kind, store: workoutStore, deviceManager: deviceManager, defaults: .standard,
                    domain: Bundle.main.bundleIdentifier, health: health, cloud: cloudSync)
                dismiss()
                afterDelete?()
            } catch {
                deleteError = error.localizedDescription
            }
        }
    }

    /// The iCloud section's values. Debug builds can fake the account with `-cloudAccount`.
    private var iCloudState: ICloudSettingsState {
        var state = ICloudSettingsState(
            account: cloudSync?.account ?? .unsupportedBuild, isOn: cloudSync?.isOn ?? false,
            launchError: cloudSync?.launchError ?? false, uploadProblem: cloudSync?.uploadProblem,
            justTurnedOff: iCloudJustTurnedOff,
            enableFailed: iCloudEnableFailed, sessionActive: deviceManager.sessionActive,
            busy: iCloudBusy || deletion != nil)
        #if DEBUG
        if let fake = LaunchOptions.cloudAccount {
            state.account = fake.account
            if fake.forceOn { state.isOn = true }
        }
        #endif
        return state
    }

    /// "Turn On Sync" was confirmed (UC-23 AC2); a failure shows the alert and leaves the switch off.
    private func turnOnICloud() {
        guard let cloudSync, !iCloudBusy, deletion == nil else { return }
        iCloudBusy = true
        Task {
            defer { iCloudBusy = false }
            if await cloudSync.setEnabled(true) {
                iCloudJustTurnedOff = false
            } else {
                iCloudEnableFailed = true
            }
        }
    }

    /// Turning off acts at once, without a dialog; local data stays (UC-23 AC3).
    private func turnOffICloud() {
        guard let cloudSync, !iCloudBusy, deletion == nil else { return }
        iCloudBusy = true
        iCloudJustTurnedOff = true
        Task {
            defer { iCloudBusy = false }
            _ = await cloudSync.setEnabled(false)
        }
    }

    private var builder: SettingsPageBuilder {
        let strap = deviceManager.strap
        var builder = SettingsPageBuilder(
            profile: stored.profile,
            weightUnit: stored.weightUnit,
            onChangeProfile: { stored.profile = $0 },
            onChangeWeightUnit: { stored.weightUnit = $0 },
            strapName: strap.rememberedName,
            strapState: strap.state,
            strapHeartRate: strap.heartRate,
            onForgetStrap: { deviceManager.forgetStrap() },
            strapDiscovered: strap.discovered,
            strapSelectedID: strap.rememberedID,
            // `select` ends the scan; the page stays open and keeps listing nearby straps (UC-03 AC1).
            onSelectStrap: { strap in
                deviceManager.selectStrap(strap)
                deviceManager.startStrapScan()
            },
            onStartStrapScan: { deviceManager.startStrapScan() },
            onStopStrapScan: { deviceManager.stopStrapScan() },
            rememberedRowerName: deviceManager.rememberedRowerName,
            rowerConnection: deviceManager.device.connection,
            isDemo: deviceManager.isDemo,
            onForgetRower: { deviceManager.forgetRememberedRower() },
            onSetDemo: { on in
                if on { deviceManager.startDemo() } else { deviceManager.endDemo() }
            },
            showDemoOnHome: showDemoOnHome,
            onSetShowDemoOnHome: { showDemoOnHome = $0 },
            autoPause: autoPause,
            onSetAutoPause: { autoPause = $0 },
            strokeRateSource: StrokeRateSource(rawValue: strokeRateSourceRaw) ?? .strokeCount,
            onSetStrokeRateSource: { strokeRateSourceRaw = $0.rawValue },
            appearance: AppAppearance(stored: appearanceRaw),
            onSetAppearance: { appearanceRaw = $0.rawValue },
            pipAppearance: PiPAppearance(stored: pipAppearanceRaw),
            onSetPipAppearance: { pipAppearanceRaw = $0.rawValue },
            pipFormat: PiPFormat(stored: pipFormatRaw),
            onSetPipFormat: { pipFormatRaw = $0.rawValue },
            showsPipFormat: Self.offersPipFormat,
            phaseSound: phaseSound,
            onSetPhaseSound: { phaseSound = $0 },
            voice: voice,
            onSetVoice: { voice = $0 },
            calorieSource: CalorieSource.effective(
                preferred: CalorieSource(rawValue: calorieSourceRaw) ?? .estimate,
                profile: stored.profile, year: CurrentYear.value),
            onSetCalorieSource: { source in
                if CalorieSettings.select(source, defaults: .standard, year: CurrentYear.value) {
                    calorieSourceRaw = source.rawValue
                }
            },
            weeklyGoal: WeeklyGoalStorage.decode(goalData).current(now: Date(), calendar: .current),
            // Not while sync is switching: the wipe reopens the store too (S10 review M1).
            canDeleteAllData: DataDeletionRules.isEnabled(sessionActive: deviceManager.sessionActive,
                                                          iCloudBusy: iCloudBusy, deleting: false),
            deletingAllData: deletion,
            onDeleteAllData: deleteAllData,
            healthState: health?.state ?? .unavailable,
            healthNeedsExplanation: health?.needsExplanation ?? false,
            onToggleHealth: { on in
                guard let health else { return }
                if on { Task { await health.enable() } } else { health.disable() }
            },
            iCloud: iCloudState,
            onTurnOnICloud: turnOnICloud,
            onTurnOffICloud: turnOffICloud,
            onAppear: { Task { await health?.refresh() } })
        #if DEBUG
        builder.openDeveloper = openDeveloper
        #endif
        return builder
    }
}

#if DEBUG
extension SettingsPageBuilder {
    /// Overview fixture: profile, goal 20 km, rower remembered, strap at 132 bpm, Health and iCloud on.
    static var filledFixture: SettingsPageBuilder {
        SettingsPageBuilder(
            profile: Fixtures.profile, year: Fixtures.profileYear, strapName: Fixtures.strapName,
            strapState: .connected, strapHeartRate: 132, rememberedRowerName: Fixtures.deviceName,
            weeklyGoal: .distance(km: 20), healthState: .on, iCloud: ICloudSettingsState(isOn: true))
    }

    /// Overview fixture: iCloud on without an account (paused), strap remembered with Bluetooth off.
    static var pausedFixture: SettingsPageBuilder {
        SettingsPageBuilder(
            profile: Fixtures.profile, year: Fixtures.profileYear, strapName: Fixtures.strapName,
            strapState: .bluetoothOff, rememberedRowerName: Fixtures.deviceName, healthState: .off,
            iCloud: ICloudSettingsState(account: .noAccount, isOn: true))
    }
}

#Preview("Profile page: empty") {
    NavigationStack { SettingsPageBuilder().page(.profile) }
}

#Preview("Profile page: filled") {
    NavigationStack { SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear).page(.profile) }
}

#Preview("Profile page: pounds") {
    NavigationStack {
        SettingsPageBuilder(profile: Fixtures.profile, weightUnit: .lb, year: Fixtures.profileYear).page(.profile)
    }
}

#Preview("Profile page: filled, 320 pt") {
    NavigationStack { SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear).page(.profile) }
        .frame(width: 320, height: 568)
}

#Preview("Metrics page: stroke rate console") {
    NavigationStack { SettingsPageBuilder(strokeRateSource: .consoleSmoothed).page(.metrics) }
}

#Preview("Metrics page: calories estimate") {
    NavigationStack {
        SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear, calorieSource: .estimate)
            .page(.metrics)
    }
}

#Preview("Metrics page: calories unavailable") {
    NavigationStack {
        SettingsPageBuilder(profile: Profile(birthYear: 1980), year: Fixtures.profileYear).page(.metrics)
    }
}

#Preview("Rower page: none remembered") {
    NavigationStack { SettingsPageBuilder().page(.rower) }
}

#Preview("Rower page: connected") {
    NavigationStack {
        SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName,
                            rowerConnection: .connected(name: Fixtures.deviceName)).page(.rower)
    }
}

#Preview("Rower page: not connected") {
    NavigationStack { SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName).page(.rower) }
}

#Preview("Rower page: demo on") {
    NavigationStack { SettingsPageBuilder(isDemo: true).page(.rower) }
}

#Preview("Rower page: demo hidden on Home") {
    NavigationStack { SettingsPageBuilder(showDemoOnHome: false).page(.rower) }
}

#Preview("Health page: off") {
    NavigationStack { SettingsPageBuilder(healthState: .off, healthNeedsExplanation: true).page(.health) }
}

#Preview("Health page: on") {
    NavigationStack { SettingsPageBuilder(healthState: .on).page(.health) }
}

#Preview("Health page: denied") {
    NavigationStack { SettingsPageBuilder(healthState: .denied).page(.health) }
}

#Preview("Health page: enable failed") {
    NavigationStack { SettingsPageBuilder(healthState: .off, healthNeedsExplanation: true).page(.health) }
        .healthEnableFailedAlert(isPresented: true, onDismiss: {})
}

#Preview("Health page: earlier workouts offer") {
    NavigationStack { SettingsPageBuilder(healthState: .on).page(.health) }
        .healthBackfillAlert(count: 12, onBackfill: {}, onDecline: {})
}

#Preview("iCloud page: on") {
    NavigationStack { SettingsPageBuilder(iCloud: ICloudSettingsState(isOn: true)).page(.iCloud) }
}

#Preview("Data page: sync off") {
    NavigationStack { SettingsPageBuilder().page(.data) }
}

#Preview("Data page: delete disabled during session") {
    NavigationStack { SettingsPageBuilder(canDeleteAllData: false).page(.data) }
}

#Preview("Data page: delete failed") {
    NavigationStack { SettingsPageBuilder().page(.data) }
        .deleteFailedAlert(message: "The operation couldn't be completed. (disk full)", onDismiss: {})
}

#Preview("Data page: delete all data confirmation") {
    NavigationStack { SettingsPageBuilder(confirmsDeleteOnAppear: .deleteAll).page(.data) }
}

#Preview("Data page: delete on all devices confirmation") {
    NavigationStack {
        SettingsPageBuilder(confirmsDeleteOnAppear: .allDevices, iCloud: ICloudSettingsState(account: .available, isOn: true))
            .page(.data)
    }
}

#Preview("Data page: reset this device confirmation") {
    NavigationStack {
        SettingsPageBuilder(confirmsDeleteOnAppear: .resetThisDevice,
                            iCloud: ICloudSettingsState(account: .available, isOn: true))
            .page(.data)
    }
}

#Preview("Data page: sync on, two actions") {
    NavigationStack {
        SettingsPageBuilder(iCloud: ICloudSettingsState(account: .available, isOn: true)).page(.data)
    }
}

#Preview("Data page: deleting") {
    NavigationStack { SettingsPageBuilder(deletingAllData: .deleteAll).page(.data) }
}

#Preview("Data page: resetting this device") {
    NavigationStack {
        SettingsPageBuilder(deletingAllData: .resetThisDevice, iCloud: ICloudSettingsState(account: .available, isOn: true))
            .page(.data)
    }
}
#endif
