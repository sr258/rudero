import Foundation
import Observation
import SwiftUI
import Testing
import RowerKit
#if os(iOS)
import UIKit
#endif
@testable import Rower

/// Session lifecycle of `SessionController` (S03 Decisions 23, 23a, 24): desired state,
/// `sessionActive`, demo lock and the stored level. The BLE rower is never started here.
/// The session runs on `RowerActor` (NFR-24): `settled()` waits until the actions sent so far
/// ran and their result is shown.
@MainActor
struct SessionControllerTests {
    let defaults: UserDefaults
    let deviceManager: DeviceManager
    let strap = FakeHeartRateSensor()
    let controller: SessionController

    init() {
        let suite = "SessionControllerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        deviceManager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: strap, bluetoothAllowed: true)
        controller = SessionController(deviceManager: deviceManager, defaultsSuite: suite)
    }

    @Test func beginStartsSessionWithDefaultLevel() async {
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.engine != nil)
        #expect(controller.engine?.level == SessionController.defaultLevel)
        #expect(controller.engine?.autoPause == true)
        #expect(deviceManager.sessionActive)
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .running, level: 9))
    }

    @Test func beginWithTargetStoresRecentTargets() async {
        for target in [SessionTarget.distance(meters: 2_000), nil, .time(seconds: 600)] {
            controller.begin(target: target)
            await controller.settled()
            controller.cancel()
            await controller.settled()
        }
        #expect(controller.recentTargets.items == [.time(seconds: 600), .distance(meters: 2_000)])
    }

    @Test func removeRecentIsStoredAtOnce() async {
        for target in [SessionTarget.distance(meters: 2_000), .time(seconds: 600)] {
            controller.begin(target: target)
            await controller.settled()
            controller.cancel()
            await controller.settled()
        }
        controller.removeRecent(.time(seconds: 600))
        #expect(controller.recentTargets.items == [.distance(meters: 2_000)])
    }

    @Test func beginTwiceIsIgnored() async {
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        controller.begin(target: .strokes(100))
        await controller.settled()
        #expect(controller.engine?.target == nil)
    }

    @Test func beginReadsStoredLevelAndAutoPause() async {
        defaults.set(14, forKey: SessionController.lastLevelKey)
        defaults.set(false, forKey: SessionController.autoPauseKey)
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.engine?.level == 14)
        #expect(controller.engine?.autoPause == false)
    }

    @Test func storedLevelOutOfRangeIsClamped() async {
        defaults.set(40, forKey: SessionController.lastLevelKey)
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.engine?.level == 24)
    }

    @Test func levelChangeIsStored() async {
        controller.begin(target: nil)
        controller.changeLevel(by: 2)
        await controller.settled()
        #expect(defaults.integer(forKey: SessionController.lastLevelKey) == 11)
        controller.cancel()
        await deviceManager.settled()
        // Home: the console idles in *paused* at the last level.
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 11))
    }

    @Test func cancelReturnsHome() async {
        controller.begin(target: nil)
        controller.cancel()
        await controller.settled()
        await deviceManager.settled()
        #expect(controller.engine == nil)
        #expect(controller.summary == nil)
        #expect(!deviceManager.sessionActive)
        #expect(deviceManager.device.desired.runState == .paused)
    }

    /// UC-08 AC5: under 10 s there is no result, straight back to Home.
    @Test func endUnderTenSecondsIsDiscarded() async {
        controller.begin(target: nil)
        controller.changeLevel(by: 3)
        controller.end()
        await controller.settled()
        await deviceManager.settled()
        #expect(controller.engine == nil)
        #expect(controller.summary == nil)
        #expect(!deviceManager.sessionActive)
        // S03 F2: the console keeps the level of the session (no motor movement).
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 12))
    }

    @Test func demoCannotBeSwitchedDuringSession() async {
        controller.begin(target: nil)
        await controller.settled()
        deviceManager.startDemo()
        #expect(!deviceManager.isDemo)
        controller.cancel()
        await controller.settled()
        deviceManager.startDemo()
        #expect(deviceManager.isDemo)
        controller.begin(target: nil)
        await controller.settled()
        deviceManager.endDemo()
        #expect(deviceManager.isDemo)
        controller.cancel()
        await controller.settled()
        deviceManager.endDemo()
        #expect(!deviceManager.isDemo)
    }

    /// UC-06 AC3: reaching the target plays the sound, sends *paused* at the current level
    /// (S03 F2: never *stopped*, whose level 00 moves the motor) and shows "Target reached"
    /// (UC-08 AC8); Finish shows the result.
    /// Uses the demo rower (connects after about 1 s) and a 1 s time target.
    @Test func targetReachedPlaysSoundStopsAndShowsResult() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        var sounds = 0
        var offerShownAtSound = true
        controller.playTargetSound = { [controller] in
            sounds += 1
            offerShownAtSound = controller.cooldown != nil
        }
        try await waitUntil { isConnected }
        #expect(isConnected)
        controller.begin(target: .time(seconds: 1))
        controller.start()
        try await waitUntil { controller.cooldown != nil }
        await deviceManager.settled()
        #expect(sounds == 1)
        #expect(!offerShownAtSound)
        #expect(controller.engine == nil)
        #expect(controller.summary == nil)
        let level = SessionController.defaultLevel
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: level))
        controller.finish()
        await controller.settled()
        #expect(controller.summary?.targetReached == true)
        #expect(controller.summary?.cooldown == nil)
        #expect(controller.isUnsavedDemo)
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: level))
        controller.finishDemo()
        await controller.settled()
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: level))
    }

    /// Ending a session without a target makes no sound.
    @Test func endWithoutTargetMakesNoSound() async {
        var sounds = 0
        controller.playTargetSound = { sounds += 1 }
        controller.begin(target: nil)
        controller.end()
        await controller.settled()
        #expect(sounds == 0)
    }

    #if os(iOS)
    /// UC-05 AC4: the screen does not lock while a session exists.
    @Test func screenLockDisabledDuringSession() async {
        controller.begin(target: nil)
        await controller.settled()
        #expect(controller.keepsDisplayAwake)
        controller.cancel()
        await controller.settled()
        #expect(!controller.keepsDisplayAwake)
    }
    #endif

    /// NFR-20 (Decision 23a): the background does not stop the device during a session; it is
    /// stopped when the session ends in the background.
    @Test func backgroundKeepsDeviceRunningDuringSession() async {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        await deviceManager.settled()
        #expect(deviceManager.device.connection != .searching)
        controller.begin(target: nil)
        await controller.settled()
        deviceManager.scenePhaseChanged(.background)
        await deviceManager.settled()
        #expect(deviceManager.device.connection != .searching)
        controller.cancel()
        await controller.settled()
        await deviceManager.settled()
        #expect(deviceManager.device.connection == .searching)
    }

    // MARK: Heart rate strap (UC-03 AC3, AC5; S05 Decisions 7, 10)

    /// The strap's value wins; without the rower there is no rower value.
    @Test func strapHeartRateIsUsed() async {
        await strap.setHeartRate(150)
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.snapshot?.heartRate == 150)
        #expect(controller.snapshot?.heartRateSource == .strap)
    }

    /// No strap value: the demo rower's heart rate is used; a strap value then takes over
    /// without an explicit update (the session follows the strap).
    @Test func rowerUsedWithoutStrapThenStrapTakesOver() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        try await waitUntil { isConnected }
        controller.begin(target: nil)
        defer { controller.cancel() }
        controller.start()
        try await waitUntil { controller.snapshot?.heartRate != nil }
        #expect(controller.snapshot?.heartRateSource == .rower)
        await strap.setHeartRate(77)
        try await waitUntil { controller.snapshot?.heartRateSource == .strap }
        #expect(controller.snapshot?.heartRate == 77)
    }

    /// UC-03 AC5: no source delivers: no heart rate, the session keeps running.
    @Test func noSourceShowsNoHeartRate() async {
        await strap.setHeartRate(150)
        controller.begin(target: nil)
        defer { controller.cancel() }
        await strap.setHeartRate(nil)
        controller.update()
        await controller.settled()
        #expect(controller.engine != nil)
        #expect(controller.snapshot?.heartRate == nil)
        #expect(controller.snapshot?.heartRateSource == nil)
    }

    /// Decision 10: the strap follows the scene phase like the rower, also in demo mode, and
    /// keeps running in the background during a session (NFR-20).
    @Test func strapFollowsScenePhase() async {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        await deviceManager.settled()
        #expect(await strap.startCount == 1)
        #expect(await strap.stopCount == 0)
        deviceManager.scenePhaseChanged(.background)
        await deviceManager.settled()
        #expect(await strap.stopCount == 1)
        deviceManager.scenePhaseChanged(.active)
        controller.begin(target: nil)
        await controller.settled()
        deviceManager.scenePhaseChanged(.background)
        await deviceManager.settled()
        #expect(await strap.stopCount == 1)
        controller.cancel()
        await controller.settled()
        await deviceManager.settled()
        #expect(await strap.stopCount == 2)
        #expect(await strap.startCount == 2)
    }

    @Test func forgetAllDevicesForgetsStrap() async {
        deviceManager.forgetAllDevices()
        await deviceManager.settled()
        #expect(await strap.forgetCount == 1)
    }

    /// UC-09 AC4: the stroke-rate source follows the stored setting within one update.
    @Test func strokeRateSourceFollowsSetting() async {
        controller.begin(target: nil)
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.engine?.strokeRateSource == .strokeCount)
        defaults.set(StrokeRateSource.consoleSmoothed.rawValue, forKey: SessionController.strokeRateSourceKey)
        controller.update()
        await controller.settled()
        #expect(controller.engine?.strokeRateSource == .consoleSmoothed)
        defaults.set(StrokeRateSource.strokeCount.rawValue, forKey: SessionController.strokeRateSourceKey)
        controller.update()
        await controller.settled()
        #expect(controller.engine?.strokeRateSource == .strokeCount)
    }

    @Test func strokeRateSourceStoredValueIsRead() {
        #expect(SessionController.strokeRateSource(defaults) == .strokeCount)
        defaults.set("bogus", forKey: SessionController.strokeRateSourceKey)
        #expect(SessionController.strokeRateSource(defaults) == .strokeCount)
        defaults.set("consoleSmoothed", forKey: SessionController.strokeRateSourceKey)
        #expect(SessionController.strokeRateSource(defaults) == .consoleSmoothed)
    }

    /// UC-04 AC1 / UC-08 AC1: a user pause tells the console *running*, the demo rower rests.
    @Test func demoRestsDuringUserPause() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        try await waitUntil { isConnected }
        controller.begin(target: nil)
        controller.start()
        try await waitUntil { controller.engine?.phase == .running }
        #expect(controller.engine?.phase == .running)
        #expect(await !isResting())
        controller.pause()
        await controller.settled()
        await deviceManager.settled()
        #expect(controller.engine?.phase == .paused(.user))
        #expect(await isResting())
        #expect(deviceManager.device.desired.runState == .running)
        controller.resume()
        await controller.settled()
        #expect(await !isResting())
        controller.pause()
        await controller.settled()
        #expect(await isResting())
        controller.end()
        await controller.settled()
        #expect(await !isResting())
        controller.cancel()
        controller.discard()
    }

    @Test func demoRestingClearedOnCancel() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        try await waitUntil { isConnected }
        controller.begin(target: nil)
        controller.start()
        try await waitUntil { controller.engine?.phase == .running }
        controller.pause()
        await controller.settled()
        #expect(await isResting())
        controller.cancel()
        await controller.settled()
        #expect(await !isResting())
    }

    /// NFR-24: the engine, the recording and the device callbacks run on `RowerActor`, off
    /// the main thread; the controller only shows the published values.
    @Test func sessionRunsOffTheMainThread() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        try await waitUntil { isConnected }
        let probe = ThreadProbe()
        let hub = deviceManager.hub
        await probe.install(on: hub)
        controller.begin(target: nil)
        defer { controller.cancel() }
        controller.start()
        try await waitUntil { controller.snapshot?.distanceMeters ?? 0 > 0 }
        #expect(controller.engine?.phase == .running)
        let (calls, onMain) = await probe.result()
        #expect(calls > 0)
        #expect(!onMain)
    }

    @Test func phaseTextPerPhase() {
        #expect(LiveView.phaseText(.paused(.user)) == LocalizedStringKey("Paused – row to continue"))
        // Live screen and PiP (S11c Decision 5, UC-29 AC9b).
        #expect(LiveView.phaseText(.paused(.connection)) == LocalizedStringKey("Connection lost"))
        #expect(LiveView.phaseText(.paused(.auto)) == LocalizedStringKey("Auto-paused"))
        #expect(LiveView.phaseText(.paused(.console)) == LocalizedStringKey("Paused at the console"))
        #expect(LiveView.phaseText(.ready) == LocalizedStringKey("Ready – start rowing"))
        #expect(LiveView.phaseText(.running) == nil)
        #expect(LiveView.phaseText(.ended(.user)) == nil)
    }

    /// Polls `condition` for up to 4 s (the demo rower and the session tick run in real time).
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<40 {
            await deviceManager.settled()
            await controller.settled()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private var isConnected: Bool {
        if case .connected = deviceManager.device.connection { return true }
        return false
    }

    private func isResting() async -> Bool {
        let hub = deviceManager.hub
        return await Task { @RowerActor in hub.demo?.isResting ?? false }.value
    }
}

/// Records on which thread the device's change callbacks run, wrapping the session's own
/// callback (`DeviceHub.onChange`), so the session engine runs inside the probe.
@RowerActor final class ThreadProbe {
    private var calls = 0
    private var onMain = false

    func install(on hub: DeviceHub) {
        let session = hub.onChange
        hub.onChange = { [weak self] in
            self?.calls += 1
            if pthread_main_np() != 0 { self?.onMain = true }
            session?()
        }
    }

    func result() -> (Int, Bool) { (calls, onMain) }
}

/// Heart rate strap driven by the tests; lives on `RowerActor` like the real one.
@RowerActor
final class FakeHeartRateSensor: HeartRateSensor {
    private(set) var state: StrapState = .none
    private(set) var heartRate: Int?
    private(set) var rememberedID: UUID?
    private(set) var rememberedName: String?
    private(set) var discovered: [DiscoveredStrap] = []
    var onChange: (@RowerActor () -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var forgetCount = 0

    nonisolated init() {}

    func setHeartRate(_ bpm: Int?) {
        heartRate = bpm
        onChange?()
    }

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func startScan() {}
    func stopScan() {}
    func select(_ strap: DiscoveredStrap) {
        rememberedID = strap.id
        rememberedName = strap.name
        onChange?()
    }
    func forget() {
        forgetCount += 1
        rememberedID = nil
        rememberedName = nil
        onChange?()
    }
}

/// Interval announcements of `SessionController` (S06 Decisions 25, 26; UC-10 AC4) with
/// injected sound and speech closures and a test clock. The demo rower provides the connection;
/// auto-pause is off so only the clock drives the phases.
@MainActor
struct AnnouncementTests {
    let defaults: UserDefaults
    let deviceManager: DeviceManager
    let clock = TestClock()
    let controller: SessionController
    let log = AnnouncementLog()

    /// 3 × 0:10 / 0:05: work 0–10, rest 10–15, work 15–25, rest 25–30, work 30–40 s.
    static let workout = IntervalWorkout(repetitions: 3, work: IntervalPhase(length: .time(seconds: 10)),
                                         rest: IntervalPhase(length: .time(seconds: 5)))

    init() {
        let suite = "AnnouncementTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: SessionController.autoPauseKey)
        deviceManager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor())
        let clock = clock
        controller = SessionController(deviceManager: deviceManager, defaultsSuite: suite, clock: { clock.now })
        let log = log
        controller.playPhaseSound = { log.phaseSounds += 1 }
        controller.playTick = { log.ticks += 1 }
        controller.playTargetSound = { log.targetSounds += 1 }
        controller.speak = { log.speech.append($0) }
    }

    @Test func firstWorkPhaseIsAnnouncedOnStart() async throws {
        try await startIntervals()
        defer { stop() }
        #expect(log.phaseSounds == 1)
        #expect(log.speech == ["Work, 1 of 3, 10 seconds"])
    }

    @Test func readyAnnouncesNothing() async throws {
        try await connectDemo()
        defer { stop() }
        controller.begin(target: .intervals(Self.workout))
        await advance(to: 3)
        #expect(log.phaseSounds == 0)
        #expect(log.speech.isEmpty)
    }

    @Test func phaseChangeAnnouncesOnce() async throws {
        try await startIntervals()
        defer { stop() }
        await advance(to: 10)
        await advance(to: 11)
        #expect(log.phaseSounds == 2)
        #expect(log.speech == ["Work, 1 of 3, 10 seconds", "Rest, 5 seconds"])
        await advance(to: 15)
        #expect(log.speech.last == "Work, 2 of 3, 10 seconds")
    }

    /// Background wake: only the newest phase is announced.
    @Test func severalBoundariesAnnounceOnlyTheNewest() async throws {
        try await startIntervals()
        defer { stop() }
        await advance(to: 26)
        #expect(controller.snapshot?.interval?.phaseIndex == 3)
        #expect(log.phaseSounds == 2)
        #expect(log.speech == ["Work, 1 of 3, 10 seconds", "Rest, 5 seconds"])
    }

    @Test func restCountdownTicksThreeTimes() async throws {
        try await startIntervals()
        defer { stop() }
        for second in 10...15 { await advance(to: second) }
        // Repeated updates within the same second do not tick again.
        await advance(to: 14)
        #expect(log.ticks == 3)
    }

    @Test func soundSwitchOffPlaysNoSounds() async throws {
        defaults.set(false, forKey: Announcer.phaseSoundKey)
        try await startIntervals()
        defer { stop() }
        for second in 10...40 { await advance(to: second) }
        #expect(log.phaseSounds == 0 && log.ticks == 0 && log.targetSounds == 0)
        #expect(log.speech.count == 6)
        #expect(log.speech.last == "Workout complete")
    }

    @Test func voiceOffSpeaksNothing() async throws {
        defaults.set(false, forKey: Announcer.voiceKey)
        try await startIntervals()
        defer { stop() }
        for second in 10...40 { await advance(to: second) }
        #expect(log.speech.isEmpty)
        #expect(log.phaseSounds == 5)
        #expect(log.ticks == 6)
        #expect(log.targetSounds == 1)
    }

    @Test func intervalEndPlaysTargetSoundAndSaysComplete() async throws {
        try await startIntervals()
        defer { stop() }
        for second in 10...39 { await advance(to: second) }
        #expect(log.targetSounds == 0)
        await advance(to: 40)
        guard case .offer(let title, let result, _, _, _) = controller.cooldown else {
            Issue.record("No cooldown offer")
            return
        }
        #expect(title == .workoutComplete)
        #expect(result.targetReached)
        #expect(log.targetSounds == 1)
        #expect(log.speech.last == "Workout complete")
        #expect(log.speech.count == 6)
    }

    /// S09e Decision 13: no announcements during the cooldown.
    @Test func cooldownAnnouncesNothing() async throws {
        try await startIntervals()
        defer { stop() }
        for second in 10...40 { await advance(to: second) }
        let (phaseSounds, ticks, speech) = (log.phaseSounds, log.ticks, log.speech)
        controller.coolDown()
        await controller.settled()
        for second in 41...70 { await advance(to: second) }
        #expect(controller.hasCooldown || controller.summary != nil)
        #expect(log.phaseSounds == phaseSounds && log.ticks == ticks && log.targetSounds == 1)
        #expect(log.speech == speech)
    }

    /// Programs end with the target sound and "Workout complete"; segment changes are silent.
    @Test func programEndSaysComplete() async throws {
        try await connectDemo()
        defer { stop() }
        controller.begin(target: .program(ProgramRun(programID: 0, minutes: 10, peakLevel: 12)))
        controller.start()
        await controller.settled()
        for second in stride(from: 30, to: 600, by: 30) { await advance(to: second) }
        #expect(log.phaseSounds == 0 && log.ticks == 0 && log.speech.isEmpty)
        await advance(to: 600)
        guard case .offer(.workoutComplete, _, _, _, _) = controller.cooldown else {
            Issue.record("No Workout complete offer")
            return
        }
        #expect(log.targetSounds == 1)
        #expect(log.speech == ["Workout complete"])
    }

    /// A normal target plays the target sound only (no voice) and respects the sound switch.
    @Test func normalTargetSoundRespectsSwitch() async throws {
        try await connectDemo()
        defer { stop() }
        controller.begin(target: .time(seconds: 20))
        controller.start()
        await controller.settled()
        await advance(to: 20)
        guard case .offer(.targetReached, _, _, _, _) = controller.cooldown else {
            Issue.record("No Target reached offer")
            return
        }
        #expect(log.targetSounds == 1)
        #expect(log.speech.isEmpty)
        controller.finish()
        controller.finishDemo()

        defaults.set(false, forKey: Announcer.phaseSoundKey)
        controller.begin(target: .time(seconds: 20))
        controller.start()
        await controller.settled()
        await advance(to: 40)
        #expect(controller.cooldown != nil)
        #expect(log.targetSounds == 1)
    }

    /// Voice and duration words share the catalog's language (Decision 25).
    @Test func voiceLanguageAndTexts() {
        #expect(Announcer.voiceLanguage == "en")
        #expect(Announcer.voiceLocale.language.languageCode?.identifier == "en")
        #expect(Announcer.lengthText(.time(seconds: 90)) == "1 minute, 30 seconds")
        #expect(Announcer.lengthText(.time(seconds: 3_600)) == "1 hour")
        #expect(Announcer.lengthText(.distance(meters: 500)) == "500 meters")
        let rest = PlannedPhase(index: 1, isWork: false, repetition: 1,
                                phase: IntervalPhase(length: .distance(meters: 200)))
        #expect(Announcer.phaseText(rest, repetitions: 8) == "Rest, 200 meters")
    }

    // MARK: - Helpers

    private func advance(to seconds: Int) async {
        clock.now = .seconds(seconds)
        controller.update()
        await controller.settled()
    }

    private func connectDemo() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        for _ in 0..<40 {
            await deviceManager.settled()
            if case .connected = deviceManager.device.connection { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("Demo rower did not connect")
    }

    private func startIntervals() async throws {
        try await connectDemo()
        controller.begin(target: .intervals(Self.workout))
        controller.start()
        await controller.settled()
        #expect(controller.engine?.phase == .running)
    }

    private func stop() {
        controller.cancel()
        controller.finish()
        controller.finishDemo()
        deviceManager.scenePhaseChanged(.background)
    }
}

@MainActor final class AnnouncementLog {
    var phaseSounds = 0
    var ticks = 0
    var targetSounds = 0
    var speech: [String] = []
}

/// UC-14: the ghost in `SessionController` (S09 Decision 19).
@MainActor
struct SessionControllerGhostTests {
    let defaults: UserDefaults
    let deviceManager: DeviceManager
    let controller: SessionController

    init() {
        let suite = "SessionControllerGhostTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        deviceManager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor(),
                                      bluetoothAllowed: true)
        controller = SessionController(deviceManager: deviceManager, defaultsSuite: suite)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            await deviceManager.settled()
            await controller.settled()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    @Test func fixedPaceGhostHasStatusEndsWithResultAndIsCleared() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        defer { deviceManager.scenePhaseChanged(.background) }
        try await waitUntil { if case .connected = deviceManager.device.connection { true } else { false } }
        let ghost = Ghost(source: .fixedPace(secondsPer500: 120))
        controller.begin(target: .time(seconds: 1), ghost: ghost, rememberFixedPace: 120)
        await controller.settled()
        let status = try #require(controller.ghostStatus)
        #expect(status.lead == 0)
        #expect(status.ownFraction == 0 && status.ghostFraction == 0)
        #expect(defaults.integer(forKey: SessionController.fixedPaceKey) == 120)
        controller.start()
        try await waitUntil { controller.cooldown != nil }
        // No ghost lane at "Target reached" and during the cooldown (S09e Decision 13).
        #expect(controller.ghostStatus == nil)
        controller.coolDown()
        await controller.settled()
        #expect(controller.hasCooldown)
        #expect(controller.ghostStatus == nil)
        controller.finish()
        await controller.settled()
        #expect(controller.summary?.targetReached == true)
        #expect(controller.ghostResult != nil)
        #expect(controller.ghostStatus == nil)
        controller.finishDemo()
        await controller.settled()
        #expect(controller.ghostResult == nil)
    }

    @Test func fallbackGhostDoesNotWriteFixedPace() async {
        controller.begin(target: .distance(meters: 500), ghost: Ghost(source: .fixedPace(secondsPer500: 130)))
        await controller.settled()
        #expect(controller.ghostStatus != nil)
        #expect(defaults.object(forKey: SessionController.fixedPaceKey) == nil)
        controller.cancel()
        await controller.settled()
        #expect(controller.ghostStatus == nil)
        #expect(controller.ghostResult == nil)
    }

    @Test func beginDuringSessionKeepsTheFirstGhost() async {
        let first = Ghost(source: .fixedPace(secondsPer500: 130))
        controller.begin(target: .distance(meters: 500), ghost: first)
        defer { controller.cancel() }
        await controller.settled()
        controller.begin(target: .distance(meters: 1000), ghost: Ghost(source: .fixedPace(secondsPer500: 90)),
                         rememberFixedPace: 90)
        await controller.settled()
        #expect(controller.ghost == first)
        #expect(defaults.object(forKey: SessionController.fixedPaceKey) == nil)
    }

    /// A race against a saved workout sends the reference's first level in *ready* and locks − / +
    /// (UC-14 AC5); the level becomes the last level (Decision 14).
    @Test func savedWorkoutGhostLocksTheReferenceLevel() async throws {
        let samples = [WorkoutSample(t: 0, distance: 0, strokes: 0, calories: 0, level: 13),
                       WorkoutSample(t: 60, distance: 250, strokes: 20, calories: 10, level: 15)]
        let reference = WorkoutSummary(
            id: UUID(), startDate: .now, target: .distance(meters: 500), targetReached: true,
            elapsed: .seconds(120), distanceMeters: 500, strokes: 40, calories: 20,
            averagePace: .seconds(120), averageSPM: 20, maxSPM: 22, averageHR: nil, maxHR: nil)
        let ghost = try #require(Ghost(reference: reference, samples: samples))
        controller.begin(target: .distance(meters: 500), ghost: ghost)
        defer { controller.cancel() }
        await controller.settled()
        await deviceManager.settled()
        let snapshot = try #require(controller.snapshot)
        #expect(snapshot.levelLocked)
        #expect(snapshot.level == 13)
        #expect(deviceManager.device.desired.level == 13)
        #expect(defaults.integer(forKey: SessionController.lastLevelKey) == 13)
        controller.changeLevel(by: 1)
        await controller.settled()
        #expect(controller.snapshot?.level == 13)
    }

    @Test func noGhostMeansNoStatus() async {
        controller.begin(target: .distance(meters: 500))
        defer { controller.cancel() }
        await controller.settled()
        #expect(controller.ghostStatus == nil)
    }
}
