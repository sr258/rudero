import Foundation
import Observation
import RowerKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The main-actor face of a rowing session (S03 Decision 23, NFR-24). `SessionRunner` runs
/// the engine, recording and checkpoints on `RowerActor`; this object sends it the user's
/// actions in order and shows the state it publishes (at most every 100 ms), plays the
/// sounds and speech, keeps the display awake and marks the session active for
/// `DeviceManager`.
///
/// S04: records 1 Hz samples, checkpoints the workout to the store (Decision 12), shows the
/// summary after the end and saves or discards it; recovers an unsaved workout on launch
/// (Decision 14).
@MainActor @Observable
final class SessionController {
    /// The running session; `nil` on Home and while the summary shows.
    private(set) var engine: SessionEngine?
    /// `engine != nil`, changed only when that does: views that only switch on it are not
    /// redrawn for every engine update.
    private(set) var hasEngine = false
    /// The display is kept awake (UC-05 AC4); tests read this instead of the process-wide flag,
    /// which sessions of tests running in parallel also set.
    @ObservationIgnored private(set) var keepsDisplayAwake = false
    /// Summary of the ended or recovered workout, shown until Save, Discard or Done
    /// (UC-08 AC4, UC-16).
    private(set) var summary: WorkoutSummary?
    /// Result against the ghost, set with `summary` (UC-14 AC4); not stored.
    private(set) var ghostResult: GhostResult?
    /// Opponent of the current session; `nil` without one (recovered sessions have none).
    private(set) var ghost: Ghost?
    /// Samples of the shown summary (empty until a recovered workout's samples are decoded).
    private(set) var samples: [WorkoutSample] = []
    /// "Target reached" offer or running cooldown (UC-08 AC8); `nil` otherwise. `snapshot` then
    /// holds the frozen result (offer) or the cooldown's values, and `summary` stays `nil`
    /// until Finish or the cooldown's end.
    private(set) var cooldown: LiveCooldown?
    /// `cooldown != nil`, changed only when that does (like `hasEngine`).
    private(set) var hasCooldown = false
    /// Cooldown samples of the shown summary (UC-08 AC8); empty without a cooldown.
    private(set) var cooldownSamples: [WorkoutSample] = []
    /// The summary is a workout recovered after the app was closed (UC-16 AC3).
    private(set) var recovered = false
    /// The current session or summary belongs to demo mode and is not stored (UC-04 AC3).
    private(set) var isUnsavedDemo = false
    /// Session time of the last engine update.
    private(set) var now: Duration = .zero
    /// The live values at the time of the last update; `nil` without a session.
    private(set) var snapshot: SessionSnapshot?
    /// Time the current `snapshot` was received.
    private(set) var snapshotReceivedAt = Date.now
    /// Lead and lane positions against the ghost; `nil` without a session or ghost (UC-14 AC1).
    private(set) var ghostStatus: GhostStatus?
    /// Signals that the target was reached (UC-06 AC3); replaced in tests.
    @ObservationIgnored var playTargetSound: () -> Void
    /// Interval phase change and rest countdown sounds, and the voice (S06 Decision 25);
    /// replaced in tests.
    @ObservationIgnored var playPhaseSound: () -> Void
    @ObservationIgnored var playTick: () -> Void
    @ObservationIgnored var speak: (String) -> Void
    /// Debug `-saveDemoSessions` (Decision 13): demo sessions are stored like real ones.
    @ObservationIgnored var recordsDemoSessions = false {
        didSet {
            let records = recordsDemoSessions
            run { $0.recordsDemoSessions = records }
        }
    }

    nonisolated static let lastLevelKey = "session.lastLevel"
    nonisolated static let autoPauseKey = "session.autoPause"
    nonisolated static let strokeRateSourceKey = "session.strokeRateSource"
    nonisolated static let recentTargetsKey = "session.recentTargets"
    nonisolated static let fixedPaceKey = "ghost.fixedPace"
    /// The last cooldown level (S09e Decision 5): per device, not synced.
    nonisolated static let cooldownLastLevelKey = "cooldown.lastLevel"
    nonisolated static let defaultLevel = 9

    @ObservationIgnored private let deviceManager: DeviceManager
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let runner: SessionRunner
    @ObservationIgnored private let announcer: Announcer
    #if os(macOS)
    /// Keeps the display awake while a session runs (Decision 27).
    @ObservationIgnored private var displayActivity: (any NSObjectProtocol)?
    #endif

    /// - Parameters:
    ///   - store: `nil` in previews; nothing is recorded to disk then.
    ///   - defaultsSuite: `UserDefaults` suite of the settings; `nil` is `.standard`.
    ///   - clock: monotonic session time; tests drive it.
    init(deviceManager: DeviceManager, store: WorkoutStore? = nil, defaultsSuite: String? = nil,
         clock: @escaping @Sendable () -> Duration = SessionController.continuousClock()) {
        self.deviceManager = deviceManager
        defaults = UserDefaults.suite(defaultsSuite)
        let announcer = Announcer()
        self.announcer = announcer
        playTargetSound = { announcer.targetSound() }
        playPhaseSound = { announcer.phaseSound() }
        playTick = { announcer.tick() }
        speak = { announcer.speak($0) }
        let mainTasks = deviceManager.mainTasks
        // `self` is not available before all properties are set; the closures reach it through `box`.
        let box = WeakBox()
        runner = SessionRunner(
            hub: deviceManager.hub, store: store, defaultsSuite: defaultsSuite, clock: clock,
            deliver: { state in mainTasks.send { @MainActor in box.controller?.apply(state) } },
            announce: { event in mainTasks.send { @MainActor in box.controller?.play(event) } })
        box.controller = self
        run { $0.connect() }
    }

    /// Time since the call, from `ContinuousClock`.
    nonisolated static func continuousClock() -> @Sendable () -> Duration {
        let origin = ContinuousClock.now
        return { origin.duration(to: .now) }
    }

    /// The last 3 distinct targets started, newest first (UC-06 AC4).
    var recentTargets: RecentTargets { Self.recentTargets(defaults) }

    nonisolated static func recentTargets(_ defaults: UserDefaults) -> RecentTargets {
        guard let data = defaults.data(forKey: recentTargetsKey),
              let recents = try? JSONDecoder().decode(RecentTargets.self, from: data) else { return RecentTargets() }
        return recents
    }

    /// "Remove from Recent" (I-22): takes the target out of the stored list at once.
    func removeRecent(_ target: SessionTarget) {
        var recents = recentTargets
        recents.remove(target)
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: Self.recentTargetsKey) }
    }

    /// The stored stroke-rate source; missing or unknown values mean `.strokeCount` (UC-09 AC4).
    nonisolated static func strokeRateSource(_ defaults: UserDefaults) -> StrokeRateSource {
        defaults.string(forKey: strokeRateSourceKey).flatMap(StrokeRateSource.init(rawValue:)) ?? .strokeCount
    }

    // MARK: - Actions

    /// "Just row" (`target == nil`) or "Row with a target" (UC-05 AC1, UC-06), optionally against
    /// a ghost. `rememberFixedPace` is only passed for a fixed pace the user chose; it is stored
    /// for the next time (Decision 19).
    func begin(target: SessionTarget?, ghost: Ghost? = nil, rememberFixedPace: Int? = nil) {
        run { $0.begin(target: target, ghost: ghost, rememberFixedPace: rememberFixedPace) }
    }

    func start() { run { $0.start() } }
    func pause() { run { $0.pause() } }
    func resume() { run { $0.resume() } }
    func changeLevel(by delta: Int) { run { $0.changeLevel(by: delta) } }

    /// End confirmed (UC-08 AC4/AC5, UC-02 AC4): shows the summary, or goes straight back to
    /// Home when the session is shorter than 10 s (the record is discarded).
    func end() { run { $0.end() } }

    /// Cancel in *ready*: drops the session without a result. Nothing was stored yet (the
    /// record is created at the first *running*).
    func cancel() { run { $0.cancel() } }

    /// Save on the summary (UC-16 AC2): back to Home.
    func save() { run { $0.save() } }

    /// Discard confirmed on the summary (UC-16 AC2): deletes the record, back to Home.
    func discard() { run { $0.discard() } }

    /// Done on a demo summary (UC-04 AC3): back to Home, nothing is stored.
    func finishDemo() { run { $0.finishDemo() } }

    /// Cool down at "Target reached" (UC-08 AC8): the console runs again at the cooldown level.
    func coolDown() { run { $0.coolDown() } }

    /// Finish at "Target reached" or during the cooldown: shows the summary.
    func finish() { run { $0.finish() } }

    /// Cooldown level − / + (before and during the cooldown).
    func changeCooldownLevel(by delta: Int) { run { $0.changeCooldownLevel(by: delta) } }

    #if DEBUG
    /// `-demoCooldown` (S09e Decision 19): demo session at "Target reached" with a 100 m result
    /// (0:25) at end level 10, without rowing.
    func beginAtTargetReached() {
        let fixture = Self.demoCooldownFixture()
        run { $0.beginAtTargetReached(fixture: fixture, endLevel: 10) }
    }

    nonisolated static func demoCooldownFixture(now: Date = Date()) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: now.addingTimeInterval(-25), target: .distance(meters: 100),
                       targetReached: true, elapsed: .seconds(25), distanceMeters: 100, strokes: 9,
                       calories: 2, averagePace: .seconds(125), averageSPM: 22, maxSPM: 24,
                       averageHR: nil, maxHR: nil)
    }
    #endif

    /// Going to the background during a session writes a checkpoint (Decision 12).
    func enteredBackground() { checkpointBeforeSuspension { $0.enteredBackground() } }

    /// `.inactive` (Control Center, app switcher) can be the last callback before a kill
    /// (UC-16 AC3), so it writes a checkpoint too.
    func becameInactive() { checkpointBeforeSuspension { $0.becameInactive() } }

    /// The checkpoint is queued on `RowerActor` and the store actor; on iOS a background task
    /// keeps the app running until every store operation issued so far (also a save after End)
    /// is on disk, so a suspension right after the scene change cannot lose it (UC-16 AC3).
    private func checkpointBeforeSuspension(_ operation: @escaping @RowerActor @Sendable (SessionRunner) -> Void) {
        #if os(iOS)
        let assertion = BackgroundAssertion()
        let runner = runner, mainTasks = deviceManager.mainTasks
        deviceManager.actorTasks.send { @RowerActor in
            operation(runner)
            // Not awaited inside the ordered queue: device callbacks must not wait for the disk.
            Task { @RowerActor in
                await runner.storeIdle()
                mainTasks.send { @MainActor in assertion.end() }
            }
        }
        #else
        run(operation)
        #endif
    }

    /// Shows the newest unsaved workout as a recovered summary (Decision 14). Runs once per
    /// launch, before any session.
    func recoverOnLaunch() {
        let runner = runner
        deviceManager.actorTasks.send { @RowerActor in await runner.recoverOnLaunch() }
    }

    /// Feeds the current device state into the engine (tests with an injected clock).
    func update() { run { $0.update() } }

    /// Returns when every action sent so far ran and its result is shown (tests).
    func settled() async {
        let mainTasks = deviceManager.mainTasks
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            run { runner in
                runner.publishNow()
                mainTasks.send { done.resume() }
            }
        }
    }

    /// Waits until all store operations issued so far are done (tests).
    func storeIdle() async {
        await settled()
        let runner = runner
        await Task { @RowerActor in await runner.storeIdle() }.value
    }

    // MARK: - Runner

    private func run(_ operation: @escaping @RowerActor @Sendable (SessionRunner) -> Void) {
        let runner = runner
        deviceManager.actorTasks.send { @RowerActor in operation(runner) }
    }

    private func apply(_ state: SessionState) {
        let hadEngine = engine != nil
        let wasLive = engine != nil || cooldown != nil
        engine = state.engine
        if hasEngine != (state.engine != nil) { hasEngine = state.engine != nil }
        if snapshot != state.snapshot { snapshot = state.snapshot; snapshotReceivedAt = .now }
        if ghostStatus != state.ghostStatus { ghostStatus = state.ghostStatus }
        if summary != state.summary { summary = state.summary }
        if ghostResult != state.ghostResult { ghostResult = state.ghostResult }
        if ghost != state.ghost { ghost = state.ghost }
        if samples != state.samples { samples = state.samples }
        if cooldown != state.cooldown { cooldown = state.cooldown }
        if hasCooldown != (state.cooldown != nil) { hasCooldown = state.cooldown != nil }
        if cooldownSamples != state.cooldownSamples { cooldownSamples = state.cooldownSamples }
        if recovered != state.recovered { recovered = state.recovered }
        if isUnsavedDemo != state.isUnsavedDemo { isUnsavedDemo = state.isUnsavedDemo }
        now = state.now
        if deviceManager.sessionActive != state.sessionActive { deviceManager.sessionActive = state.sessionActive }
        // The display also stays on at "Target reached" and during the cooldown.
        let isLive = state.engine != nil || state.cooldown != nil
        if wasLive != isLive { setScreenLockDisabled(isLive) }
        if hadEngine != (state.engine != nil) {
            // Audio session work when a session starts and ends, never at launch (S09c Decision 15).
            if state.engine != nil { announcer.sessionStarted() } else { announcer.sessionEnded() }
        }
    }

    // MARK: - Announcements (Decision 25)

    private var phaseSoundOn: Bool { defaults.object(forKey: Announcer.phaseSoundKey) as? Bool ?? true }
    private var voiceOn: Bool { defaults.object(forKey: Announcer.voiceKey) as? Bool ?? true }

    private func play(_ event: SessionEvent) {
        switch event {
        case .targetReached(let target):
            // UC-06 AC3 target sound (respects the phase sound switch); intervals and programs
            // also say "Workout complete".
            if phaseSoundOn { playTargetSound() }
            switch target {
            case .intervals, .program:
                if voiceOn { speak(Announcer.completeText) }
            default:
                break
            }
        case .phaseStarted(let phase, let repetitions):
            if phaseSoundOn { playPhaseSound() }
            if voiceOn { speak(Announcer.phaseText(phase, repetitions: repetitions)) }
        case .countdownTick:
            if phaseSoundOn { playTick() }
        }
    }

    /// The display stays on while an engine exists (UC-05 AC4, Decision 27).
    private func setScreenLockDisabled(_ disabled: Bool) {
        keepsDisplayAwake = disabled
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #else
        if disabled, displayActivity == nil {
            // The reason is a diagnostic string (`pmset -g assertions`), not shown in the UI,
            // so it is not localized.
            displayActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Rowing session")
        } else if !disabled, let activity = displayActivity {
            ProcessInfo.processInfo.endActivity(activity)
            displayActivity = nil
        }
        #endif
    }
}

#if os(iOS)
/// A UIKit background task from creation until `end()` or expiry.
@MainActor private final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Workout checkpoint") { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif

/// Lets the runner's callbacks reach the controller without a retain cycle.
@MainActor private final class WeakBox {
    weak var controller: SessionController?
}
