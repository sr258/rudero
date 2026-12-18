import Foundation
import RowerKit

/// What the UI shows of a session, published by `SessionRunner` (NFR-24: ready values).
struct SessionState: Sendable {
    /// The running session; `nil` on Home and while the summary shows.
    var engine: SessionEngine?
    /// The live values at `now`; `nil` without a session.
    var snapshot: SessionSnapshot?
    /// Lead and lane positions against the ghost; `nil` without a session or ghost (UC-14 AC1).
    var ghostStatus: GhostStatus?
    var summary: WorkoutSummary?
    var ghostResult: GhostResult?
    var ghost: Ghost?
    var samples: [WorkoutSample] = []
    /// "Target reached" offer or running cooldown (S09e Decision 13); `nil` otherwise.
    var cooldown: LiveCooldown?
    /// Cooldown samples of the shown summary (UC-08 AC8); empty without a cooldown.
    var cooldownSamples: [WorkoutSample] = []
    var recovered = false
    var isUnsavedDemo = false
    /// Session time of the last engine update.
    var now: Duration = .zero
    /// From the start of a session until Done, Cancel or discard (S03 Decision 23a).
    var sessionActive = false
}

/// A reached target waiting for Finish or Cool down (S09e Decision 13, review M5).
struct CooldownOffer: Equatable, Sendable {
    /// The frozen result; published as the summary on Finish.
    var summary: WorkoutSummary
    var title: CooldownTitle
    /// The engine's level at "Target reached"; the console stays *paused* at it.
    var endLevel: Int
    /// The level Cool down starts with (`CooldownLevel.preset`, changed by − / +).
    var level: Int
    var bounds: ClosedRange<Int>
    var kind: RowerKind

    init(summary: WorkoutSummary, endLevel: Int, lastCooldownLevel: Int?, range: ClosedRange<Int>,
         kind: RowerKind) {
        self.summary = summary
        title = summary.target.map(CooldownRules.title(for:)) ?? .targetReached
        self.endLevel = endLevel
        self.kind = kind
        if kind == .manual {
            // A manual rower has no level row; commands carry the session level as before (Decision 6).
            level = endLevel
            bounds = endLevel...endLevel
        } else {
            level = CooldownLevel.preset(last: lastCooldownLevel, endLevel: endLevel, range: range)
            bounds = CooldownLevel.bounds(endLevel: endLevel, range: range)
        }
    }

    /// − / + before the cooldown: the same bounds as during it; never on a manual rower.
    mutating func changeLevel(by delta: Int) {
        guard kind != .manual, bounds.contains(level + delta) else { return }
        level += delta
    }

    /// The frozen result as live values, so the live screen has a snapshot to show.
    var snapshot: SessionSnapshot {
        SessionSnapshot(phase: .ended(.targetReached), elapsed: summary.elapsed,
                        distanceMeters: summary.distanceMeters, strokes: summary.strokes,
                        calories: summary.calories, strokeRate: nil, heartRate: nil,
                        pace: summary.averagePace, level: level, target: summary.target,
                        targetProgress: 1, targetRemaining: 0,
                        estimatedCalories: summary.estimatedCalories,
                        calorieSource: summary.calorieSource ?? .console)
    }
}

/// What is sent to the console around a cooldown (S09e "Device commands").
enum CooldownCommand {
    /// The offer keeps the console *paused* at the end level; a cooldown sends its own desired
    /// state (*running* at the cooldown level, *paused* at it once ended); otherwise the engine's.
    static func state(offer: CooldownOffer?, cooldown: CooldownSession?, engine: SessionEngine?) -> DesiredState? {
        if let cooldown { return cooldown.desired }
        if let offer { return DesiredState(runState: .paused, level: offer.endLevel) }
        return engine?.desired
    }

    /// Level of the *paused* state sent on the way back to Home: the cooldown level after a
    /// cooldown (the motor does not move again), else the session's last level (S03 F2).
    static func homeLevel(lastCooldownLevel: Int?, lastLevel: Int) -> Int {
        lastCooldownLevel ?? lastLevel
    }
}

/// Sounds and speech of a session (S06 Decision 25); played on the main actor.
enum SessionEvent: Sendable {
    /// The target was reached (UC-06 AC3); intervals and programs also say "Workout complete".
    case targetReached(SessionTarget?)
    /// An interval phase started.
    case phaseStarted(PlannedPhase, repetitions: Int)
    /// One second of the rest countdown.
    case countdownTick
}

/// Runs one rowing session on `RowerActor` (S03 Decision 23, NFR-24): feeds the device state
/// into `SessionEngine`, writes the engine's desired state back to the device, records 1 Hz
/// samples, checkpoints to the store (S04 Decision 12) and recovers an unsaved workout on
/// launch (Decision 14). `SessionController` is its main-actor face.
///
/// The engine is updated after every change of the device's reading, connection or the strap
/// (`DeviceHub.onChange`) and every second (clock, auto-pause, time target).
@RowerActor
final class SessionRunner {
    /// Debug `-saveDemoSessions` (Decision 13): demo sessions are stored like real ones.
    var recordsDemoSessions = false

    private let hub: DeviceHub
    private let store: WorkoutStore?
    private let defaultsSuite: String?
    /// Opened on first use on `RowerActor` (`UserDefaults` is not `Sendable`).
    private lazy var defaults = UserDefaults.suite(defaultsSuite)
    private let clock: @Sendable () -> Duration
    private let deliver: @Sendable (SessionState) -> Void
    private let announce: @Sendable (SessionEvent) -> Void
    private var publisher: Throttle?

    private var engine: SessionEngine?
    /// Calorie profile and effective source fixed at Start; the cooldown uses the same (Decision 9).
    private var calorieStart: (profile: CalorieProfile?, source: CalorieSource) = (nil, .console)
    private var summary: WorkoutSummary?
    private var ghostResult: GhostResult?
    private var ghost: Ghost?
    private var samples: [WorkoutSample] = []
    private var recovered = false
    private var isUnsavedDemo = false
    private var sessionActive = false
    private var recorder = WorkoutRecorder()
    /// "Target reached" waiting for Finish or Cool down (S09e Decision 13).
    private var cooldownOffer: CooldownOffer?
    private var cooldown: CooldownSession?
    private var cooldownRecorder = WorkoutRecorder()
    private var cooldownSamples: [WorkoutSample] = []
    /// The frozen result while an offer or cooldown exists; the published `summary` stays `nil`
    /// until Finish or the cooldown's end (review M5).
    private var pendingSummary: WorkoutSummary?
    /// `receivedAt` of the reading present when Cool down was tapped: it is not the cooldown's
    /// baseline, the first reading received after it is (Decision 7).
    private var staleReadingAt: Duration?
    /// Level of the cooldown that ended; Home keeps the motor there.
    private var endedCooldownLevel: Int?
    private var now: Duration = .zero
    /// Id and start of the stored workout; set at the first transition into *running*.
    private var workoutID: UUID?
    private var startDate = Date()
    private var lastCheckpoint: Duration?
    /// Time of the last checkpoint written for `.inactive` or `.background`.
    private var lastSynchronousCheckpoint: Duration?
    private var lastPhase: SessionPhase?
    /// Snapshot of the previous update, compared for announcements (Decision 25).
    private var lastAnnounced: SessionSnapshot?
    /// Store operations run one after the other, so a late checkpoint never overtakes a
    /// discard or save.
    private var storeTask: Task<Void, Never>?
    private var didRecover = false
    private var tickTask: Task<Void, Never>?

    nonisolated init(hub: DeviceHub, store: WorkoutStore?, defaultsSuite: String?,
                     clock: @escaping @Sendable () -> Duration,
                     deliver: @escaping @Sendable (SessionState) -> Void,
                     announce: @escaping @Sendable (SessionEvent) -> Void) {
        self.hub = hub
        self.store = store
        self.defaultsSuite = defaultsSuite
        self.clock = clock
        self.deliver = deliver
        self.announce = announce
    }

    /// Starts publishing; the first operation sent to the runner.
    func connect() {
        publisher = Throttle { [weak self] in
            guard let self else { return }
            self.deliver(self.state)
        }
        hub.onChange = { [weak self] in self?.update() }
        publisher?.flush()
    }

    /// Publishes the current state now (tests, `SessionController.settled()`).
    func publishNow() {
        publisher?.flush()
    }

    /// During an offer or cooldown `snapshot` holds its values (the frozen result, or the
    /// cooldown's) and the ghost status is `nil` (Decision 13).
    private var state: SessionState {
        let engineSnapshot = engine?.snapshot(at: now)
        var snapshot = engineSnapshot
        var live: LiveCooldown?
        if let cooldown {
            let cooldownSnapshot = cooldown.snapshot(at: now)
            snapshot = cooldownSnapshot
            live = .active(snapshot: cooldownSnapshot, bounds: cooldown.range)
        } else if let offer = cooldownOffer {
            snapshot = offer.snapshot
            live = .offer(title: offer.title, result: offer.summary, level: offer.level, bounds: offer.bounds,
                         endLevel: offer.endLevel)
        }
        return SessionState(engine: engine, snapshot: snapshot, ghostStatus: engineSnapshot.flatMap(ghostStatus),
                            summary: summary, ghostResult: ghostResult, ghost: ghost, samples: samples,
                            cooldown: live, cooldownSamples: cooldownSamples,
                            recovered: recovered, isUnsavedDemo: isUnsavedDemo, now: now,
                            sessionActive: sessionActive)
    }

    private var lastLevel: Int {
        defaults.object(forKey: SessionController.lastLevelKey) as? Int ?? SessionController.defaultLevel
    }

    /// The remembered cooldown level (Decision 5); `nil` on a fresh install.
    private var lastCooldownLevel: Int? {
        defaults.object(forKey: SessionController.cooldownLastLevelKey) as? Int
    }

    /// An ended session that has not shown its summary yet.
    private var isCoolingDownOrOffered: Bool { cooldownOffer != nil || cooldown != nil }

    // MARK: - Actions

    /// "Just row" (`target == nil`) or "Row with a target" (UC-05 AC1, UC-06), optionally against
    /// a ghost; ignored while a session or summary exists. `rememberFixedPace` is only passed for
    /// a fixed pace the user chose; it is stored for the next time (Decision 19).
    func begin(target: SessionTarget?, ghost: Ghost?, rememberFixedPace: Int?) {
        guard engine == nil, summary == nil, !isCoolingDownOrOffered else { return }
        if let rememberFixedPace { defaults.set(rememberFixedPace, forKey: SessionController.fixedPaceKey) }
        if let target {
            var recents = SessionController.recentTargets(defaults)
            recents.add(target)
            if let data = try? JSONEncoder().encode(recents) {
                defaults.set(data, forKey: SessionController.recentTargetsKey)
            }
        }
        self.ghost = ghost
        ghostResult = nil
        let device = hub.device
        let info = device.effectiveInfo
        let at = clock()
        resetRecording()
        isUnsavedDemo = hub.demo != nil && !recordsDemoSessions
        calorieStart = CalorieSettings.sessionStart(defaults: defaults, year: CurrentYear.value)
        engine = SessionEngine(
            target: target, level: lastLevel, levelRange: info.levelRange, kind: info.kind,
            autoPause: defaults.object(forKey: SessionController.autoPauseKey) as? Bool ?? true,
            reading: device.reading, at: at,
            // A race against a saved workout replays its levels, locked (UC-14 AC5).
            raceLevels: ghost?.levelSchedule,
            calorieProfile: calorieStart.profile, calorieSource: calorieStart.source)
        engine?.strokeRateSource = SessionController.strokeRateSource(defaults)
        sessionActive = true
        update()
        startTicking()
    }

    func start() { mutate { $0.start(at: $1) } }
    func pause() { mutate { $0.pause(at: $1) } }
    func resume() { mutate { $0.resume(at: $1) } }
    func changeLevel(by delta: Int) { mutate { engine, _ in engine.changeLevel(by: delta) } }

    func end() {
        guard var engine else { return }
        let at = clock()
        engine.end(at: at)
        apply(engine, at: at)
    }

    func cancel() {
        guard engine != nil else { return }
        if let workoutID { enqueue { await $0.discard(id: workoutID) } }
        close()
    }

    func save() {
        guard summary != nil else { return }
        if let workoutID, !isUnsavedDemo { enqueue { await $0.save(id: workoutID) } }
        close()
    }

    func discard() {
        guard summary != nil else { return }
        if let workoutID { enqueue { await $0.discard(id: workoutID) } }
        close()
    }

    func finishDemo() {
        guard summary != nil else { return }
        close()
    }

    // MARK: - Cooldown (UC-08 AC8)

    /// Finish on the offer (no cooldown) or during the cooldown: shows the summary.
    func finish() {
        if var cooldown {
            let at = clock()
            cooldown.finish(at: at)
            applyCooldown(cooldown, at: at)
        } else if cooldownOffer != nil {
            cooldownOffer = nil
            // The workout was checkpointed as `.ended` at "Target reached"; nothing changed.
            publish(pendingSummary)
        }
    }

    /// Cool down on the offer: a `CooldownSession` at the offered level; the console runs again
    /// at that level.
    func coolDown() {
        guard let offer = cooldownOffer, cooldown == nil else { return }
        let at = clock()
        cooldownOffer = nil
        var session = CooldownSession(level: offer.level, range: offer.bounds, kind: offer.kind, at: at,
                                      calorieProfile: calorieStart.profile, calorieSource: calorieStart.source)
        session.strokeRateSource = SessionController.strokeRateSource(defaults)
        staleReadingAt = hub.device.reading?.receivedAt
        cooldownRecorder = WorkoutRecorder()
        cooldownSamples = []
        cooldown = session
        if offer.kind != .manual { defaults.set(session.level, forKey: SessionController.cooldownLastLevelKey) }
        updateCooldown()
        startTicking()
    }

    /// − / + on the offer or during the cooldown, within the cooldown bounds.
    func changeCooldownLevel(by delta: Int) {
        if var cooldown {
            cooldown.changeLevel(by: delta)
            applyCooldown(cooldown, at: clock())
        } else if var offer = cooldownOffer {
            offer.changeLevel(by: delta)
            cooldownOffer = offer
            publisher?.trigger()
        }
    }

    #if DEBUG
    /// `-demoCooldown` (Decision 19): a demo session straight at "Target reached" with `fixture`
    /// as the result, without rowing. The demo rower rows on Cool down as usual.
    func beginAtTargetReached(fixture: WorkoutSummary, endLevel: Int) {
        guard engine == nil, summary == nil, !isCoolingDownOrOffered else { return }
        resetRecording()
        isUnsavedDemo = hub.demo != nil && !recordsDemoSessions
        let info = hub.device.effectiveInfo
        let offer = CooldownOffer(summary: fixture, endLevel: endLevel, lastCooldownLevel: lastCooldownLevel,
                                  range: info.levelRange, kind: info.kind)
        holdAtTargetReached(offer)
        sessionActive = true
        now = clock()
        publisher?.trigger()
    }
    #endif

    /// Holds the result and waits at "Target reached" with the console *paused* at the end level.
    private func holdAtTargetReached(_ offer: CooldownOffer) {
        pendingSummary = offer.summary
        cooldownOffer = offer
        if let desired = CooldownCommand.state(offer: offer, cooldown: nil, engine: nil) {
            hub.device.desired = desired
        }
        setDemoResting(false)
    }

    private func updateCooldown() {
        guard var cooldown else { return }
        let device = hub.device
        let at = clock()
        var connected = false
        if case .connected = device.connection { connected = true }
        var reading = device.reading
        if let current = reading, let stale = staleReadingAt {
            if current.receivedAt == stale { reading = nil } else { staleReadingAt = nil }
        }
        cooldown.strokeRateSource = SessionController.strokeRateSource(defaults)
        cooldown.update(reading: reading, connected: connected, kind: device.effectiveInfo.kind,
                        strapHeartRate: hub.strap.heartRate, at: at)
        applyCooldown(cooldown, at: at)
    }

    /// Sends the cooldown's desired state, remembers its level, records and checkpoints it; at
    /// its end publishes the summary with the cooldown.
    private func applyCooldown(_ cooldown: CooldownSession, at: Duration) {
        now = at
        defer { publisher?.trigger() }
        if cooldown.kind != .manual, cooldown.level != lastCooldownLevel {
            defaults.set(cooldown.level, forKey: SessionController.cooldownLastLevelKey)
        }
        if let desired = CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil) {
            hub.device.desired = desired
        }
        let snapshot = cooldown.snapshot(at: at)
        guard cooldown.phase != .ended else {
            stopTicking()
            self.cooldown = nil
            endedCooldownLevel = cooldown.level
            // The idle seconds after the last stroke are not kept (Decision 7, review M4).
            cooldownRecorder.finish(snapshot, kind: cooldown.kind)
            cooldownRecorder.trim(toSecond: Int(cooldown.elapsed(at: at).components.seconds))
            cooldownSamples = cooldownRecorder.samples
            var summary = pendingSummary
            summary?.cooldown = cooldown.summary(at: at)
            if let summary, workoutID != nil {
                checkpoint(summary, status: .ended, cooldownSamples: cooldownRecorder.samples)
            }
            publish(summary)
            return
        }
        self.cooldown = cooldown
        if cooldown.phase == .running { cooldownRecorder.record(snapshot, kind: cooldown.kind) }
        if CheckpointPolicy.isDue(now: at, last: lastCheckpoint, enteredPause: false) {
            checkpointCooldown(cooldown, at: at)
        }
    }

    /// The `.ended` workout with the cooldown recorded so far (Decision 12).
    private func checkpointCooldown(_ cooldown: CooldownSession, at: Duration) {
        guard var summary = pendingSummary, workoutID != nil else { return }
        summary.cooldown = cooldown.summary(at: at)
        checkpoint(summary, status: .ended, cooldownSamples: cooldownRecorder.samples)
    }

    /// Ends the offer or cooldown: the summary screen opens.
    private func publish(_ summary: WorkoutSummary?) {
        pendingSummary = nil
        cooldownOffer = nil
        self.summary = summary
        publisher?.trigger()
    }

    /// Going to the background during a session writes a checkpoint (Decision 12), unless the
    /// `.inactive` transition just before it already did.
    func enteredBackground() {
        if let last = lastSynchronousCheckpoint, now - last < .seconds(2), now >= last { return }
        writeImmediateCheckpoint()
    }

    /// `.inactive` (Control Center, app switcher) can be the last callback before a kill
    /// (UC-16 AC3), so it writes the same checkpoint.
    func becameInactive() {
        writeImmediateCheckpoint()
    }

    /// Queued like every checkpoint; the store queue is short (one write at a time), so it is
    /// written within milliseconds.
    private func writeImmediateCheckpoint() {
        guard workoutID != nil, store != nil, !isUnsavedDemo else { return }
        if let engine {
            lastSynchronousCheckpoint = now
            checkpoint(engine.snapshot(at: now), target: engine.target, status: .recording)
        } else if let cooldown {
            // The offer itself was checkpointed as `.ended` at "Target reached".
            lastSynchronousCheckpoint = now
            checkpointCooldown(cooldown, at: now)
        }
    }

    /// Shows the newest unsaved workout as a recovered summary (Decision 14). Runs once per
    /// launch, before any session.
    func recoverOnLaunch() async {
        guard !didRecover else { return }
        didRecover = true
        guard let store, engine == nil, summary == nil, !isCoolingDownOrOffered,
              let (recoveredSummary, data) = await store.recoverable(),
              engine == nil, summary == nil, !isCoolingDownOrOffered else { return }
        resetRecording()
        workoutID = recoveredSummary.id
        summary = recoveredSummary
        recovered = true
        publisher?.trigger()
        let id = recoveredSummary.id
        // A cooldown recorded so far comes back with the workout (UC-16 AC3).
        let cooldownData = recoveredSummary.cooldown == nil ? nil : await store.cooldownSamplesData(id: id)
        let (decoded, decodedCooldown) = await Task.detached {
            (data.flatMap { try? WorkoutSampleCodec.decode($0) },
             cooldownData.flatMap { try? WorkoutSampleCodec.decode($0) })
        }.value
        guard summary?.id == id else { return }
        if let decoded { samples = decoded }
        if let decodedCooldown { cooldownSamples = decodedCooldown }
        publisher?.trigger()
    }

    /// Waits until all store operations issued so far are done (tests).
    func storeIdle() async {
        await storeTask?.value
    }

    // MARK: - Updates

    private func mutate(_ change: (inout SessionEngine, Duration) -> Void) {
        guard var engine else { return }
        let at = clock()
        engine.strokeRateSource = SessionController.strokeRateSource(defaults)
        change(&engine, at)
        apply(engine, at: at)
    }

    /// Feeds the current device state into the engine (idempotent, Decision 4), or into the
    /// cooldown while one runs.
    func update() {
        guard var engine else {
            updateCooldown()
            return
        }
        let device = hub.device
        let info = device.effectiveInfo
        let at = clock()
        var connected = false
        if case .connected = device.connection { connected = true }
        engine.strokeRateSource = SessionController.strokeRateSource(defaults)
        engine.update(reading: device.reading, connected: connected,
                      levelRange: info.levelRange, kind: info.kind,
                      strapHeartRate: hub.strap.heartRate, at: at)
        apply(engine, at: at)
    }

    private func apply(_ engine: SessionEngine, at: Duration) {
        now = at
        if engine.level != lastLevel {
            defaults.set(engine.level, forKey: SessionController.lastLevelKey)
        }
        let snapshot = engine.snapshot(at: at)
        defer { publisher?.trigger() }
        if case .ended = engine.phase {
            // UC-06 AC3 order: sound, *paused* at the current level to the console (S03 F2:
            // the motor must not move), then the summary.
            if engine.phase == .ended(.targetReached) { announce(.targetReached(engine.target)) }
            stopTicking()
            self.engine = nil
            if let result = engine.result {
                // The console stays *paused* at the session level while the summary shows.
                writeDesired(engine)
                recorder.finish(snapshot, kind: engine.kind)
                let id = workoutID ?? UUID()
                let summary = WorkoutSummary.make(id: id, startDate: startDate, result: result,
                                                  samples: recorder.samples)
                if workoutID != nil { checkpoint(summary, status: .ended) }
                samples = recorder.samples
                ghostResult = ghost.map { GhostResult.make(summary: summary, ghost: $0) }
                if case .ended(let reason) = engine.phase,
                   CooldownRules.offered(endReason: reason, target: engine.target) {
                    // "Target reached" waits for Finish or Cool down (UC-08 AC8, Decision 3).
                    holdAtTargetReached(CooldownOffer(
                        summary: summary, endLevel: engine.level, lastCooldownLevel: lastCooldownLevel,
                        range: hub.device.effectiveInfo.levelRange, kind: engine.kind))
                } else {
                    self.summary = summary
                }
            } else {
                if let workoutID { enqueue { await $0.discard(id: workoutID) } }
                close()
            }
            return
        }
        self.engine = engine
        writeDesired(engine)
        announcePhases(snapshot, target: engine.target)
        record(snapshot, engine: engine, at: at)
    }

    /// Sends the engine's desired state to the device. The demo rower additionally rests during
    /// a user pause, because the console is told *running* then (UC-04 AC1, UC-08 AC1).
    private func writeDesired(_ engine: SessionEngine) {
        hub.device.desired = engine.desired
        setDemoResting(engine.phase == .paused(.user))
    }

    private func setDemoResting(_ resting: Bool) {
        guard let demo = hub.demo, demo.isResting != resting else { return }
        demo.isResting = resting
    }

    private func ghostStatus(_ snapshot: SessionSnapshot) -> GhostStatus? {
        guard let ghost else { return nil }
        let seconds = snapshot.elapsed.totalSeconds
        let own = snapshot.distanceMeters
        let length = ghost.laneLength(target: snapshot.target, ownDistance: own)
        func fraction(_ meters: Double) -> Double { length > 0 ? min(max(meters / length, 0), 1) : 0 }
        return GhostStatus(lead: ghost.lead(ownDistance: own, at: seconds),
                           ownFraction: fraction(Double(own)),
                           ghostFraction: fraction(ghost.distance(at: seconds)),
                           ghostMeters: Int(ghost.distance(at: seconds).rounded()))
    }

    // MARK: - Announcements (Decision 25)

    /// Interval phase changes (only the newest when several boundaries were crossed in one
    /// update), the first work phase on *ready* → *running*, and the rest countdown.
    private func announcePhases(_ snapshot: SessionSnapshot, target: SessionTarget?) {
        let previous = lastAnnounced
        lastAnnounced = snapshot
        guard let interval = snapshot.interval, case .intervals(let workout) = target else { return }
        let started = previous?.phase == .ready && snapshot.phase == .running
        let changed = previous?.interval.map { $0.phaseIndex != interval.phaseIndex } ?? false
        if changed || (started && interval.phaseIndex == 0) {
            let phases = workout.phases
            if phases.indices.contains(interval.phaseIndex) {
                announce(.phaseStarted(phases[interval.phaseIndex], repetitions: interval.repetitions))
            }
        } else if let countdown = interval.countdown, countdown != previous?.interval?.countdown {
            announce(.countdownTick)
        }
    }

    // MARK: - Recording

    /// Records the sample of this update and writes a checkpoint when due (Decision 12).
    private func record(_ snapshot: SessionSnapshot, engine: SessionEngine, at: Duration) {
        defer { lastPhase = engine.phase }
        if workoutID == nil {
            // The record is created at the first *running*: Cancel in *ready* leaves nothing.
            guard engine.phase == .running else { return }
            workoutID = UUID()
            startDate = Date()
        }
        recorder.record(snapshot, kind: engine.kind)
        let enteredPause = Self.isPaused(engine.phase) && !(lastPhase.map(Self.isPaused) ?? false)
        if CheckpointPolicy.isDue(now: at, last: lastCheckpoint, enteredPause: enteredPause) {
            checkpoint(snapshot, target: engine.target, status: .recording)
        }
    }

    private static func isPaused(_ phase: SessionPhase) -> Bool {
        if case .paused = phase { return true }
        return false
    }

    private func checkpoint(_ snapshot: SessionSnapshot, target: SessionTarget?, status: WorkoutStatus) {
        guard let workoutID else { return }
        let summary = WorkoutSummary.make(id: workoutID, startDate: startDate, snapshot: snapshot,
                                          target: target, samples: recorder.samples)
        checkpoint(summary, status: status)
    }

    /// Encodes the samples off this actor, then writes the workout (Decision 6). Store
    /// operations run in order, so a newer checkpoint is never overwritten by an older one.
    /// `cooldownSamples` are passed on every cooldown checkpoint (ADR 0007).
    private func checkpoint(_ summary: WorkoutSummary, status: WorkoutStatus,
                            cooldownSamples: [WorkoutSample]? = nil) {
        lastCheckpoint = now
        let samples = recorder.samples
        enqueue { store in
            let (data, cooldownData) = await Task.detached {
                (try? WorkoutSampleCodec.encode(samples), cooldownSamples.flatMap { try? WorkoutSampleCodec.encode($0) })
            }.value
            await store.checkpoint(summary: summary, samplesData: data, cooldownSamplesData: cooldownData,
                                   status: status)
        }
    }

    /// Runs a store operation after the previous ones; demo sessions never touch the store
    /// (Decision 13).
    private func enqueue(_ operation: @escaping @RowerActor (WorkoutStore) async -> Void) {
        guard let store, !isUnsavedDemo else { return }
        let previous = storeTask
        storeTask = Task {
            await previous?.value
            await operation(store)
        }
    }

    private func resetRecording() {
        recorder = WorkoutRecorder()
        workoutID = nil
        lastCheckpoint = nil
        lastSynchronousCheckpoint = nil
        lastPhase = nil
        lastAnnounced = nil
        samples = []
        recovered = false
        cooldownOffer = nil
        cooldown = nil
        cooldownRecorder = WorkoutRecorder()
        cooldownSamples = []
        pendingSummary = nil
        staleReadingAt = nil
        endedCooldownLevel = nil
    }

    /// Back to Home: no session, the console idles in *paused* at the session's level
    /// (Decision 23, S03 F2).
    private func close() {
        stopTicking()
        let homeLevel = CooldownCommand.homeLevel(lastCooldownLevel: endedCooldownLevel, lastLevel: lastLevel)
        engine = nil
        summary = nil
        ghost = nil
        ghostResult = nil
        resetRecording()
        isUnsavedDemo = false
        hub.device.desired = DesiredState(runState: .paused, level: homeLevel)
        setDemoResting(false)
        sessionActive = false
        publisher?.trigger()
    }

    private func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.update()
            }
        }
    }
}
