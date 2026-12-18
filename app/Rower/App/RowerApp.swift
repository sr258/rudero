import SwiftUI

@main
struct RowerApp: App {
    @State private var deviceManager: DeviceManager
    @State private var workoutStore: WorkoutStore
    @State private var sessionController: SessionController
    @State private var healthSync: HealthSync
    @State private var cloudSync: CloudSync
    @State private var tipJar: TipJar
    /// Which Mac settings tab shows; shared by both scenes (S11b Decision 12).
    @State private var settingsNavigation = SettingsNavigation()
    #if os(iOS)
    @State private var pipController: PiPController
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LaunchTrace.mark("app init")
        #if DEBUG && os(iOS)
        if LaunchOptions.uiTestNoAnimations(arguments: ProcessInfo.processInfo.arguments) {
            UIView.setAnimationsEnabled(false)
        }
        #endif
        #if DEBUG
        LaunchOptions.applyOnboardingFlags()
        LaunchOptions.applyWeeklyGoal()
        LaunchOptions.applyRecentTargets()
        #endif
        #if DEBUG
        let deviceManager = LaunchTrace.measure("device manager") { LaunchOptions.deviceManager() }
        #else
        let deviceManager = LaunchTrace.measure("device manager") { DeviceManager() }
        #endif
        // The store opens in its final mode: with CloudKit only after consent on this device and
        // in a signed build (S10 Decisions 2, 4, 6).
        let cloudKitEnabled = CloudSync.bundleCloudKitEnabled()
        let syncsStore = CloudSync.storeUsesCloudKitAtLaunch(cloudKitEnabled: cloudKitEnabled)
        #if DEBUG
        let store = LaunchTrace.measure("store open") {
            WorkoutStore(inMemory: LaunchOptions.inMemoryStore, cloudKit: syncsStore)
        }
        #else
        let store = LaunchTrace.measure("store open") { WorkoutStore(cloudKit: syncsStore) }
        #endif
        let cloudSync = CloudSync(store: store, cloudKitEnabled: cloudKitEnabled)
        #if DEBUG
        let healthWriter = LaunchOptions.healthWriter() ?? HealthSync.platformWriter()
        #else
        let healthWriter = HealthSync.platformWriter()
        #endif
        // No HealthKit call here: the permission is read in `RootView`'s `.task` after the first
        // frame (`HealthSync.start()`, S09c Decision 13).
        let healthSync = HealthSync(writer: healthWriter)
        healthSync.store = store
        store.health = healthSync
        let controller = SessionController(deviceManager: deviceManager, store: store)
        #if DEBUG
        controller.recordsDemoSessions = LaunchOptions.saveDemoSessions
        #endif
        _deviceManager = State(initialValue: deviceManager)
        _workoutStore = State(initialValue: store)
        _sessionController = State(initialValue: controller)
        _healthSync = State(initialValue: healthSync)
        _cloudSync = State(initialValue: cloudSync)
        #if DEBUG
        _tipJar = State(initialValue: TipJar(client: LaunchOptions.tipStoreClient() ?? StoreKitTipClient()))
        #else
        _tipJar = State(initialValue: TipJar(client: StoreKitTipClient()))
        #endif
        #if os(macOS)
        WindowLevel.install()
        #else
        // Picture in Picture reads the session itself (S11 Decision 11); AVKit objects are created
        // on the first live screen, not here.
        let pipController = PiPController()
        pipController.attach(session: controller, device: deviceManager)
        _pipController = State(initialValue: pipController)
        #endif
        LaunchTrace.mark("app init end")
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let state = LaunchOptions.galleryState {
                    standalone(state)
                } else {
                    root
                }
                #else
                root
                #endif
            }
            .onAppear { LaunchTrace.firstFrame() }
        }
        #if os(macOS)
        .defaultSize(width: 480, height: 640)
        #endif
        .commands { WorkoutCommands() }
        .onChange(of: scenePhase, initial: true) { old, phase in
            deviceManager.scenePhaseChanged(phase)
            // The user may change the Health permission in the Health app (Decision 8). Not at
            // the initial call: the first read is `HealthSync.start()` (S09c Decision 13).
            // The store also refetches then while it syncs (S10 Decision 7).
            if Self.refreshesHealth(from: old, to: phase) {
                Task { await healthSync.refresh() }
                workoutStore.sceneBecameActive()
            }
            if phase == .inactive { sessionController.becameInactive() }
            if phase == .background { sessionController.enteredBackground() }
        }
        #if os(macOS)
        // The settings window (⌘,) replaces the Settings sheet on the Mac (UC-32 AC4).
        Settings {
            sharedEnvironment(MacSettingsView())
        }
        #endif
    }

    /// The Health permission is re-read when the app becomes active again, not at the initial
    /// call of `onChange(initial: true)` (both phases equal): the first read is `HealthSync.start()`.
    static func refreshesHealth(from old: ScenePhase, to new: ScenePhase) -> Bool {
        new == .active && old != new
    }

    #if DEBUG
    @MainActor @ViewBuilder private func standalone(_ state: GalleryState) -> some View {
        if state.needsNavigation {
            NavigationStack {
                state.make().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            state.make()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
        }
    }
    #endif

    /// The app's shared objects, the same for the main window and the Mac settings window.
    private func sharedEnvironment(_ content: some View) -> some View {
        content
            .modifier(CalorieSourceProvider())
            .modifier(AppAppearanceModifier())
            .environment(deviceManager)
            .environment(workoutStore)
            .environment(sessionController)
            .environment(healthSync)
            .environment(cloudSync)
            .environment(tipJar)
            .environment(settingsNavigation)
    }

    private var root: some View {
        sharedEnvironment(
            RootView()
                #if os(macOS)
                .frame(minWidth: 320, minHeight: 480)
                #endif
        )
            #if os(iOS)
            .environment(pipController)
            #endif
            .task {
                // Finishes every tip transaction that arrives while the app runs (S10 Decision 14).
                await tipJar.listen()
            }
            .task {
                // Off the first frame: the store's open result and the iCloud account (S10).
                await cloudSync.start()
            }
            .task {
                // Recovery runs once per launch, before any session (Decision 14).
                #if DEBUG
                await LaunchOptions.prepareStoreOnce(workoutStore)
                #endif
                sessionController.recoverOnLaunch()
                #if DEBUG
                LaunchOptions.applyOnce(deviceManager: deviceManager, sessionController: sessionController)
                #endif
            }
    }
}
