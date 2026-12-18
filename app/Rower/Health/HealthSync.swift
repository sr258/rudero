import Foundation
import Observation
import os
import RowerKit

/// What the Settings "Apple Health" section shows (UC-22 AC3, AC4).
enum HealthSettingState: Sendable, Equatable {
    case unavailable, off, on, denied
}

/// The "Save to Apple Health" setting and the Health side of save and delete (S06c Decisions 8, 9,
/// 11). Every Health operation runs in one serial task chain, so a quick save-then-delete keeps
/// its order. Errors are logged and never surface (UC-22 AC7).
@MainActor @Observable
final class HealthSync {
    static let enabledKey = "health.enabled"
    static let backfillOfferedKey = "health.backfillOffered"

    @ObservationIgnored let writer: HealthWriter
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var previous: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "de.rettig.rower", category: "Health")
    /// Counts the saved workouts for the earlier-workouts offer (set in `RowerApp`).
    @ObservationIgnored weak var store: WorkoutStore?

    /// The user's choice; off by default (NFR-12).
    private(set) var isEnabled: Bool
    /// `.notDetermined` until `start()` has read it (S09c Decision 13).
    private(set) var authorization: HealthAuthorization = .notDetermined
    /// Set when the earlier-workouts offer should show (UC-22 AC6); `nil` otherwise.
    var pendingBackfillCount: Int?
    /// Set when the permission request failed or showed no dialog, so the setting stayed off.
    /// Cleared by the next `enable()` and by `dismissEnableFailure()`.
    private(set) var enableFailed = false
    /// `false` until the first permission read finished: that read only learns the launch status,
    /// it is not a change in the Health app and brings no earlier-workouts offer.
    private var authorizationRead = false

    /// Cheap enough for `RowerApp.init`: no HealthKit call (NFR-24, S09c Decision 13).
    init(writer: HealthWriter, defaults: UserDefaults = .standard) {
        self.writer = writer
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    /// The first permission read, after the first frame (`.task` in `RootView`). The read runs
    /// off the main thread; `LaunchTrace` logs how long it took.
    func start() async {
        await LaunchTrace.measureAsync("health sync") { await refresh() }
    }

    /// The writer of this platform: HealthKit on iOS, nothing on the Mac (Decision 1).
    static func platformWriter() -> HealthWriter {
        #if os(iOS)
        HealthKitWriter()
        #else
        UnavailableHealthWriter()
        #endif
    }

    var isAvailable: Bool { writer.isAvailable }

    var state: HealthSettingState {
        guard isAvailable else { return .unavailable }
        guard isEnabled else { return .off }
        return authorization == .denied ? .denied : .on
    }

    /// Turning on first explains what is saved until permission is granted (UC-22 AC1).
    var needsExplanation: Bool { authorization != .authorized }

    /// A deleted workout is also removed from Health (UC-17 AC3, owner decision: only while on).
    var deletesFromHealth: Bool { isAvailable && isEnabled && authorization != .denied }

    private var writes: Bool { isAvailable && isEnabled && authorization == .authorized }

    // MARK: - Setting

    /// Asks for permission when it is not granted yet and turns the setting on afterwards. A
    /// request that throws or returns without a decision (no dialog appeared) leaves the setting
    /// off and sets `enableFailed`. Denied still turns it on.
    func enable() async {
        guard isAvailable else { return }
        enableFailed = false
        if await writer.authorization() != .authorized {
            do {
                let result = try await writer.requestAuthorization()
                let current = await writer.authorization()
                if result == .notDetermined || current == .notDetermined {
                    enableFailed = true
                }
            } catch {
                logger.error("Health permission request failed: \(String(describing: error), privacy: .public)")
                enableFailed = true
            }
        }
        await refresh()
        guard !enableFailed else { return }
        isEnabled = true
        defaults.set(true, forKey: Self.enabledKey)
        offerBackfillIfNeeded()
    }

    func dismissEnableFailure() { enableFailed = false }

    /// Turns the setting off at once; later saves are not written (UC-22 AC5).
    func disable() {
        isEnabled = false
        defaults.set(false, forKey: Self.enabledKey)
    }

    /// Re-reads the permission, which the user may change in the Health app. Granting it later
    /// while on brings the earlier-workouts offer (UC-22 AC6).
    func refresh() async {
        let current = await writer.authorization()
        let old = authorization, wasRead = authorizationRead
        authorization = current
        authorizationRead = true
        if wasRead && old != .authorized && authorization == .authorized && isEnabled {
            offerBackfillIfNeeded()
        }
    }

    /// After "Delete all data" removed the defaults domain (UC-24 AC2). The permission itself is
    /// not touched by the wipe, so it is not re-read here.
    func reset() {
        isEnabled = false
        pendingBackfillCount = nil
        enableFailed = false
    }

    // MARK: - Store hooks

    /// A workout was saved (UC-16 AC4). The samples are decoded and mapped off the main actor.
    func workoutSaved(summary: WorkoutSummary, samplesData: Data?, cooldownSamplesData: Data? = nil) {
        enqueue { [weak self] in
            await self?.write(summary: summary, samplesData: samplesData, cooldownSamplesData: cooldownSamplesData)
        }
    }

    /// The user deleted a workout (UC-17 AC3).
    func workoutDeleted(id: UUID) {
        guard deletesFromHealth else { return }
        enqueue { [weak self] in
            guard let self else { return }
            do {
                try await writer.delete(id: id)
            } catch {
                logger.error("Health delete \(id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: - Earlier workouts (UC-22 AC6)

    /// Writes every saved workout, oldest first. Writes are idempotent (Decision 6).
    func backfill(store: WorkoutStore) {
        pendingBackfillCount = nil
        enqueue { [weak self, weak store] in
            guard let store else { return }
            for summary in await store.savedSummaries(filter: .all).reversed() {
                guard let self else { return }
                await self.write(summary: summary, samplesData: store.samplesData(id: summary.id),
                                 cooldownSamplesData: summary.cooldown == nil ? nil : store.cooldownSamplesData(id: summary.id))
            }
        }
    }

    /// Waits until every queued Health operation has finished (tests).
    func idle() async {
        await previous?.value
    }

    // MARK: - Private

    /// Counts the saved workouts off the main actor (in the Health queue), then decides.
    private func offerBackfillIfNeeded() {
        enqueue { [weak self] in
            guard let self else { return }
            let count = await self.store?.savedSummaries(filter: .all).count ?? 0
            guard HealthSettingRules.offersBackfill(authorization: self.authorization,
                                                    alreadyOffered: self.defaults.bool(forKey: Self.backfillOfferedKey),
                                                    savedCount: count) else { return }
            self.defaults.set(true, forKey: Self.backfillOfferedKey)
            self.pendingBackfillCount = count
        }
    }

    /// The write gate is checked when the operation runs, so turning off also stops a backfill
    /// that is still queued (UC-22 AC5).
    private func write(summary: WorkoutSummary, samplesData: Data?, cooldownSamplesData: Data?) async {
        guard writes else { return }
        // The effective source at write time, also for the earlier-workouts batch (Decision 14).
        let source = CalorieSettings.effectiveSource(defaults: defaults, year: CurrentYear.value)
        let data = await Task.detached {
            let samples = samplesData.flatMap { try? WorkoutSampleCodec.decode($0) } ?? []
            let cooldownSamples = cooldownSamplesData.flatMap { try? WorkoutSampleCodec.decode($0) } ?? []
            return HealthWorkoutData.make(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                         source: source)
        }.value
        guard writes else { return }
        do {
            try await writer.write(id: summary.id, data: data)
        } catch {
            logger.error("Health write \(summary.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = previous
        self.previous = Task {
            await previous?.value
            await operation()
        }
    }
}
