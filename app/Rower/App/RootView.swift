import OSLog
import RowerKit
import SwiftUI

struct RootView: View {
    @Environment(DeviceManager.self) private var deviceManager
    @Environment(SessionController.self) private var controller
    @Environment(WorkoutStore.self) private var store
    @Environment(HealthSync.self) private var health: HealthSync?
    #if os(macOS)
    /// The Mac settings window's tab and developer requests (S11b Decision 12).
    @Environment(SettingsNavigation.self) private var settingsNavigation: SettingsNavigation?
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var showSettings = false
    /// The page Settings opens on (the tip note opens the support page).
    @State private var settingsRoute: SettingsRoute?
    @State private var showTipNote = false
    @AppStorage(ProfileKeys.onboardingCompleted) private var onboardingCompleted = false
    @State private var launchTabApplied = false
    /// `-settingsRoute` opened Settings once (Debug).
    @State private var launchSettingsApplied = false
    @State private var showTargetPicker = false
    /// A reference workout is being decoded: further choices are ignored (Decision 21).
    @State private var isResolvingGhost = false
    @State private var showIntervals = false
    @State private var showPrograms = false
    /// All saved workouts, fetched off the main actor once per store revision (Decision 2, NFR-24).
    @State private var saved: [WorkoutSummary] = []
    /// Dominant level per saved workout; `nil` while it is being loaded for the current `saved` (Decision 4).
    @State private var savedLevels: [UUID: Int]?
    /// The same for the demo examples, set together with them.
    @State private var demoLevels: [UUID: Int] = [:]
    /// The first fetch of `saved` finished; History and Statistics show a progress view until then.
    @State private var savedLoaded = false
    /// Demo examples with samples, generated off the main actor when demo mode turns on.
    @State private var examples: [DemoWorkoutGenerator.Workout] = []
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(WeeklyGoalStorage.historyKey) private var goalData = Data()
    @AppStorage(WeeklyGoalStorage.showOnHomeKey) private var showGoalOnHome = true
    @AppStorage(HomeModel.showDemoKey) private var showDemoOnHome = true
    /// Cached Home state of the weekly goal, recomputed when its inputs change (Decision 12).
    @State private var goalHome = WeeklyGoalHome.hidden
    @State private var goalTask: Task<Void, Never>?
    /// Whether the summary on screen is a new personal best; computed once when it appears.
    @State private var isNewBest = false
    /// The weekly goal dialog, opened from the Home card and its "…" menu (UC-20 AC2, AC5).
    @State private var showGoalSheet = false
    #if DEBUG
    /// A `NavigationPath`, so gallery states can push their own values (history row → detail).
    @State private var path = NavigationPath()
    @State private var launchRouteApplied = false
    #endif

    @SceneStorage("root.tab") private var tab = RootTab.row

    /// The end of onboarding: remember completion and start Bluetooth, unless the user chose "Later"
    /// (UC-21 AC3); then Home offers "Allow Bluetooth".
    static func completeOnboarding(defaults: UserDefaults, deviceManager: DeviceManager) {
        defaults.set(true, forKey: ProfileKeys.onboardingCompleted)
        deviceManager.bluetoothAllowed = OnboardingRules.startsBluetooth(defaults: defaults)
    }

    /// "Allow Bluetooth" on Home after "Later": starts Bluetooth, so the system dialog follows this tap.
    static func allowBluetooth(defaults: UserDefaults, deviceManager: DeviceManager) {
        defaults.removeObject(forKey: ProfileKeys.bluetoothDeferred)
        deviceManager.bluetoothAllowed = true
    }

    /// The workouts History, Statistics and the rest of the app show: the demo examples while demo
    /// mode is on, else the saved workouts (UC-17 AC5, UC-19 AC5).
    static func currentList(isDemo: Bool, saved: [WorkoutSummary],
                            examples: [DemoWorkoutGenerator.Workout]) -> [WorkoutSummary] {
        isDemo ? examples.map(\.summary) : saved
    }

    /// The level map that belongs to `currentList`; `nil` while it is loading.
    private var currentLevels: [UUID: Int]? { deviceManager.isDemo ? demoLevels : savedLevels }

    private var currentList: [WorkoutSummary] {
        Self.currentList(isDemo: deviceManager.isDemo, saved: saved, examples: examples)
    }

    private var sessionActive: Bool { controller.summary != nil || controller.hasEngine || controller.hasCooldown }

    var body: some View {
        Group {
            if sessionActive {
                // Session, summary and recovered summary replace the whole tab view (Decision 15).
                NavigationStack { content }
                    .onDisappear { tab = .row }
            } else if !onboardingCompleted {
                // Decided from the stored flag in the first frame, so Home never flashes before
                // onboarding. Also shown again after "Delete all data" (S05 Decision 12).
                OnboardingFlow {
                    Self.completeOnboarding(defaults: .standard, deviceManager: deviceManager)
                }
            } else {
                tabs
            }
        }
        .task {
            // After the first frame, off the main thread (NFR-24, S09c Decision 13).
            await health?.start()
        }
        .task(id: store.revision) {
            // Fetched off the main actor (NFR-24, S09 C12): 66 ms on the main thread with 1,000
            // workouts before.
            let fetched = await store.savedSummaries(filter: .all)
            guard !Task.isCancelled else { return }
            // The old map does not fit the new list: Statistics waits for the new one.
            savedLevels = nil
            saved = fetched
            savedLoaded = true
            let levels = await store.dominantLevels()
            guard !Task.isCancelled else { return }
            savedLevels = levels
        }
        .task(id: deviceManager.isDemo) {
            // Generated off the main actor: about two years of workouts with samples take
            // hundreds of milliseconds on an old iPad in a Debug build (S09 C8, NFR-24).
            guard deviceManager.isDemo else {
                examples = []
                demoLevels = [:]
                return
            }
            let now = Date()
            let (generated, levels) = await Task.detached(priority: .userInitiated) {
                let generated = LaunchTrace.measure("demo examples") { DemoWorkoutGenerator.examples(now: now) }
                return (generated, WorkoutStore.dominantLevels(of: generated))
            }.value
            guard !Task.isCancelled, deviceManager.isDemo else { return }
            demoLevels = levels
            examples = generated
        }
        .task(id: SummaryBestInput(id: controller.summary?.id, hasSamples: !controller.samples.isEmpty)) {
            // Compared off the main actor against every saved workout (NFR-24).
            guard let summary = controller.summary else {
                isNewBest = false
                return
            }
            // A recovered summary appears before its samples are decoded: without them its level is
            // unknown, so no badge until they arrive (the task runs again then, Decision 4).
            guard !controller.recovered || !controller.samples.isEmpty else {
                isNewBest = false
                return
            }
            let list = currentList
            let samples = controller.samples
            let levels = deviceManager.isDemo ? demoLevels : await store.dominantLevels()
            let best = await Task.detached {
                SummaryRules.isNewPersonalBest(summary, level: WorkoutLevel.dominant(samples), among: list, levels: levels)
            }.value
            guard !Task.isCancelled else { return }
            isNewBest = best
        }
        .onChange(of: saved) { updateGoalHome() }
        .onChange(of: savedLoaded) { updateGoalHome() }
        .onChange(of: examples.count) { updateGoalHome() }
        .onChange(of: deviceManager.isDemo) { updateGoalHome() }
        .onChange(of: goalData) { updateGoalHome() }
        .onChange(of: showGoalOnHome, initial: true) { updateGoalHome() }
        .onChange(of: scenePhase) { if scenePhase == .active { updateGoalHome() } }
        .onAppear {
            // Applied once at launch, so a launch that starts in a session or recovery still
            // returns to the Row tab after Save/Discard/Done.
            #if DEBUG
            if let start = LaunchOptions.startTab.flatMap(RootTab.init(rawValue:)), !launchTabApplied {
                launchTabApplied = true
                tab = start
            }
            if LaunchOptions.tipNote { showTipNote = true }
            #if os(iOS)
            if let route = LaunchOptions.settingsRoute, !launchSettingsApplied {
                launchSettingsApplied = true
                tab = .row
                settingsRoute = route
                showSettings = true
            }
            #endif
            if let route = LaunchOptions.developerRoute, !launchRouteApplied {
                launchRouteApplied = true
                tab = .row
                path.append(route)
            }
            #endif
        }
        #if DEBUG && os(macOS)
        .onChange(of: settingsNavigation?.developerRequest) { _, route in
            // A developer row in the settings window's About tab (Decision 12).
            guard let route else { return }
            settingsNavigation?.developerRequest = nil
            tab = .row
            path.append(route)
        }
        #endif
        #if DEBUG
        .task {
            // `-cycleTabs`: switches the tab every second, n rounds (I-09 repro, S09c Decision 8).
            guard let cycle = LaunchOptions.cycleTabs else { return }
            let log = Logger(subsystem: "de.rettig.rower", category: "Launch")
            for round in 1...cycle.rounds {
                for next in cycle.tabs {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    tab = next
                    log.info("cycleTabs: round \(round) tab \(next.rawValue, privacy: .public)")
                }
            }
            log.info("cycleTabs: done")
        }
        #endif
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            rowTab
                .tabItem { Label("Row", systemImage: "figure.rower") }
                .tag(RootTab.row)
            NavigationStack {
                HistoryScreen(canRowAgain: canRow, onRowAgain: rowAgain, onRace: race, summaries: currentList,
                              examples: examples, isLoading: listLoading)
            }
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(RootTab.history)
            NavigationStack {
                StatisticsScreen(summaries: currentList, levels: currentLevels, examples: examples, canRowAgain: canRow, onRowAgain: rowAgain,
                                 onRace: race, isLoading: listLoading)
            }
                .tabItem { Label("Statistics", systemImage: "chart.bar") }
                .tag(RootTab.statistics)
        }
    }

    @ViewBuilder private var rowTab: some View {
        #if DEBUG
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: DeveloperRoute.self) { route in
                    switch route {
                    case .gallery: GalleryView()
                    case .rowerDebug: RowerDebugScreen()
                    case .backup: Form { BackupSection(canRestore: true) }.formStyle(.grouped)
                    }
                }
        }
        #else
        NavigationStack { content }
        #endif
    }

    /// Save on the summary; after the 10th saved workout the one-time tip note follows on Home (UC-25 AC3).
    private func save() {
        let wasDemo = controller.isUnsavedDemo
        controller.save()
        guard !wasDemo else { return }
        Task {
            await controller.storeIdle()
            let count = await store.savedCount()
            if TipNoteRules.markShownIfDue(savedNonDemoCount: count) { showTipNote = true }
        }
    }

    /// The saved workouts are still being fetched (demo examples count as loaded).
    private var listLoading: Bool { !deviceManager.isDemo && !savedLoaded }

    /// Recomputed off the main actor; the newest request wins (NFR-24).
    private func updateGoalHome() {
        let history = WeeklyGoalStorage.decode(goalData), showOnHome = showGoalOnHome, summaries = currentList
        let loaded = !listLoading
        goalTask?.cancel()
        goalTask = Task {
            let state = await Task.detached(priority: .userInitiated) {
                WeeklyGoalHome.state(history: history, showOnHome: showOnHome, summaries: summaries,
                                     summariesLoaded: loaded, now: Date(), calendar: .current)
            }.value
            guard !Task.isCancelled else { return }
            goalHome = state
        }
    }

    /// Starts the picked target, against the chosen opponent if any (UC-14, Decision 21).
    private func startTarget(_ target: SessionTarget, _ choice: GhostChoice?) {
        switch choice {
        case nil:
            controller.begin(target: target)
        case .fixedPace(let pace):
            controller.begin(target: target, ghost: Ghost(source: .fixedPace(secondsPer500: pace)), rememberFixedPace: pace)
        case .reference(let reference):
            startReference(target, reference, loaded: nil)
        }
    }

    /// Races a saved workout from its detail, with the samples the detail already loaded.
    private func race(_ reference: WorkoutSummary, samples: [WorkoutSample]) {
        guard let target = reference.target else { return }
        tab = .row
        startReference(target, reference, loaded: samples)
    }

    /// Resolves the reference samples (the given ones, the demo example's, or decoded off the main
    /// actor) and starts the race when the guards of Decision 21 still hold.
    private func startReference(_ target: SessionTarget, _ reference: WorkoutSummary, loaded: [WorkoutSample]?) {
        guard !isResolvingGhost else { return }
        isResolvingGhost = true
        let wasDemo = deviceManager.isDemo
        let demoSamples = wasDemo ? examples.first { $0.summary.id == reference.id }?.samples : nil
        let needsData = !wasDemo && loaded == nil
        Task {
            // Fetching and decoding up to 7,200 samples must not block the main actor.
            let samples: [WorkoutSample]
            if let loaded {
                samples = loaded
            } else if let demoSamples {
                samples = demoSamples
            } else {
                let data = needsData ? await store.samplesData(id: reference.id) : nil
                samples = await Task.detached { data.flatMap { try? WorkoutSampleCodec.decode($0) } ?? [] }.value
            }
            isResolvingGhost = false
            guard OpponentRules.shouldStart(sessionActive: sessionActive, connected: canRow,
                                            isDemo: deviceManager.isDemo, wasDemo: wasDemo),
                  let ghost = Ghost(reference: reference, samples: samples) else {
                Logger(subsystem: "de.rettig.rower", category: "Ghost").info("Ghost start dropped")
                return
            }
            controller.begin(target: target, ghost: ghost)
        }
    }

    private func rowAgain(_ target: SessionTarget?) {
        tab = .row
        controller.begin(target: target)
    }

    private var canRow: Bool { Self.canRow(connection: deviceManager.device.connection) }

    /// A session (and Row again) needs a connected rower; demo counts as connected.
    static func canRow(connection: ConnectionState) -> Bool {
        if case .connected = connection { return true }
        return false
    }

    private var homeModel: HomeModel {
        let device = deviceManager.device
        let info = device.effectiveInfo
        return HomeModel(
            connection: device.connection,
            kind: info.kind,
            levelRange: info.levelRange,
            deviceInfoReceived: device.deviceInfo != nil,
            isDemo: deviceManager.isDemo,
            showDemoOnHome: showDemoOnHome,
            bluetoothDeferred: HomeModel.showsBluetoothDeferred(
                bluetoothAllowed: deviceManager.bluetoothAllowed, isDemo: deviceManager.isDemo),
            onAllowBluetooth: { Self.allowBluetooth(defaults: .standard, deviceManager: deviceManager) },
            // Disabled while a reference decodes, so no second start races it (Decision 21).
            canRow: canRow && !isResolvingGhost,
            onJustRow: { controller.begin(target: nil) },
            onRowWithTarget: { showTargetPicker = true },
            onIntervals: { showIntervals = true },
            onPrograms: { showPrograms = true },
            onSelect: { deviceManager.select($0) },
            onStartDemo: { deviceManager.startDemo() },
            onEndDemo: { deviceManager.endDemo() },
            weeklyGoal: goalHome,
            onOpenWeeklyGoal: {
                showGoalSheet = true
            },
            onHideWeeklyGoal: { showGoalOnHome = false },
            supportAddress: SupportMail.configuredAddress)
    }

    /// Session screens replace the tabs (Decision 15): no sheet, no push.
    @ViewBuilder private var content: some View {
        if let summary = controller.summary {
            SummaryView(
                summary: summary, samples: controller.samples, cooldownSamples: controller.cooldownSamples,
                mode: controller.isUnsavedDemo ? .demo : controller.recovered ? .recovered : .normal,
                zones: Profile.stored().zones(in: CurrentYear.value),
                storeUnavailable: store.isTemporary,
                ghostResult: controller.ghostResult, isNewPersonalBest: isNewBest,
                onSave: { save() },
                onDiscard: { controller.discard() },
                onDone: { controller.finishDemo() })
                .hidingNavigationBar()
        } else if controller.hasEngine || controller.hasCooldown {
            LiveScreen()
                .hidingNavigationBar()
        } else {
            home
        }
    }

    private var home: some View {
        HomeView(model: homeModel)
            .safeAreaInset(edge: .bottom) {
                if store.isTemporary {
                    Text("Workouts cannot be saved right now.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                }
            }
            .toolbar {
                ToolbarItem {
                    #if os(macOS)
                    // Opens the settings window, like ⌘, (UC-32 AC4).
                    SettingsLink {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(Text("Settings"))
                    #else
                    Button {
                        settingsRoute = nil
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(Text("Settings"))
                    #endif
                }
            }
            .sheet(isPresented: $showTargetPicker) {
                TargetPickerSheet(
                    recents: controller.recentTargets.items, references: currentLevels == nil ? [] : currentList,
                    levels: currentLevels ?? [:], isDemo: deviceManager.isDemo,
                    fixedPace: OpponentRules.pace(stored: UserDefaults.standard.object(forKey: SessionController.fixedPaceKey) as? Int),
                    onSelect: startTarget, onRemoveRecent: { controller.removeRecent($0) })
            }
            .sheet(isPresented: $showIntervals) {
                let info = deviceManager.device.effectiveInfo
                IntervalSheet(showsLevels: info.kind == .motorised, levelRange: info.levelRange) {
                    controller.begin(target: .intervals($0))
                }
            }
            .sheet(isPresented: $showPrograms) {
                ProgramSheet(levelRange: deviceManager.device.effectiveInfo.levelRange) {
                    controller.begin(target: .program($0))
                }
            }
            .tipNoteAlert(isPresented: $showTipNote) {
                #if os(macOS)
                settingsNavigation?.openForTipNote()
                openSettings()
                #else
                settingsRoute = .support
                showSettings = true
                #endif
            }
            #if os(iOS)
            // The route is set by whoever opens the sheet (gear: none), not cleared on dismiss: a
            // presentation rebuilt during launch would otherwise lose it (S11b verify).
            .sheet(isPresented: $showSettings) {
                #if DEBUG
                SettingsView(initialRoute: settingsRoute) { route in
                    showSettings = false
                    path.append(route)
                }
                #else
                SettingsView(initialRoute: settingsRoute)
                #endif
            }
            #endif
            .sheet(isPresented: $showGoalSheet) { WeeklyGoalSheet() }
    }
}

/// The root tabs; internal for the `-cycleTabs` launch argument (Debug).
enum RootTab: String {
    case row, history, statistics
}

private extension View {
    /// The live and result screens draw their own controls (Decision 19).
    @ViewBuilder func hidingNavigationBar() -> some View {
        #if os(iOS)
        toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
}

#if DEBUG
#Preview("Root") {
    let deviceManager = DeviceManager()
    RootView()
        .environment(deviceManager)
        .environment(WorkoutStore(inMemory: true))
        .environment(SessionController(deviceManager: deviceManager))
}
#endif

/// What the summary's "New personal best" depends on besides the lists: the workout and whether
/// its samples (its level) are known yet.
private struct SummaryBestInput: Equatable {
    let id: UUID?
    let hasSamples: Bool
}
