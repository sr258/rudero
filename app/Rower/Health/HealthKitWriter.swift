#if os(iOS)
import Foundation
import HealthKit
import OSLog
import RowerKit

/// Apple Health adapter (UC-22). Requests write access only; every object carries the workout id as
/// external UUID, so writes are idempotent and deletes need no read permission.
@MainActor final class HealthKitWriter: HealthWriter {
    /// Created on first use, never at launch (NFR-24, S09c Decision 13).
    private lazy var store = HKHealthStore()
    nonisolated private static let logger = Logger(subsystem: "de.rettig.rower", category: "Health")
    /// Synchronous HealthKit calls run here: neither on the main thread nor on a Swift
    /// concurrency thread, which must not block (NFR-24).
    nonisolated private static let queue = DispatchQueue(label: "de.rettig.rower.health", qos: .userInitiated)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func authorization() async -> HealthAuthorization {
        guard isAvailable else { return .notDetermined }
        let store = store
        return await withCheckedContinuation { continuation in
            Self.queue.async {
                let status: HealthAuthorization = switch store.authorizationStatus(for: HKObjectType.workoutType()) {
                case .sharingAuthorized: .authorized
                case .sharingDenied: .denied
                case .notDetermined: .notDetermined
                @unknown default: .notDetermined
                }
                continuation.resume(returning: status)
            }
        }
    }

    func requestAuthorization() async throws -> HealthAuthorization {
        guard isAvailable else { return .notDetermined }
        do {
            try await Self.request(store: store)
        } catch {
            let ns = error as NSError
            Self.logger.error("Health authorization failed: \(ns.domain, privacy: .public) \(ns.code, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw error
        }
        return await authorization()
    }

    func write(id: UUID, data: HealthWorkoutData) async throws {
        try await Self.write(store: store, id: id, data: data)
    }

    func delete(id: UUID) async throws {
        try await Self.delete(store: store, id: id, ignoringErrors: false)
    }

    // MARK: - Off the main actor (only Sendable values cross; builder and samples stay inside)

    nonisolated private static func shareTypes() -> [HKSampleType] {
        var types: [HKSampleType] = [HKObjectType.workoutType(),
                                     HKQuantityType(.activeEnergyBurned),
                                     HKQuantityType(.heartRate)]
        if #available(iOS 18.0, *) { types.append(HKQuantityType(.distanceRowing)) }
        return types
    }

    nonisolated private static func request(store: HKHealthStore) async throws {
        try await store.requestAuthorization(toShare: Set(shareTypes()), read: [])
    }

    /// Deletes every object of every written type with this external UUID. With `ignoringErrors`
    /// each error is logged; otherwise all types are tried and the first error is thrown.
    nonisolated private static func delete(store: HKHealthStore, id: UUID, ignoringErrors: Bool) async throws {
        var firstError: Error?
        for type in shareTypes() {
            let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID,
                                                        allowedValues: [id.uuidString])
            do {
                _ = try await store.deleteObjects(of: type, predicate: predicate)
            } catch let error as HKError where error.code == .errorNoData {
                // Nothing matched: not an error.
            } catch {
                logger.error("Health delete of \(type.identifier, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                if firstError == nil { firstError = error }
            }
        }
        if let firstError, !ignoringErrors { throw firstError }
    }

    nonisolated private static func write(store: HKHealthStore, id: UUID, data: HealthWorkoutData) async throws {
        // Idempotent: backfill, re-save and retry replace what was there.
        try? await delete(store: store, id: id, ignoringErrors: true)

        let metadata: [String: Any] = [HKMetadataKeyExternalUUID: id.uuidString, HKMetadataKeyIndoorWorkout: true]
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .rowing
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: data.start)
            try await fill(builder, data: data, metadata: metadata)
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    nonisolated private static func fill(_ builder: HKWorkoutBuilder, data: HealthWorkoutData,
                                         metadata: [String: Any]) async throws {

        if let kcal = data.energyKcal {
            let sample = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                                          quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(kcal)),
                                          start: data.start, end: data.end, metadata: metadata)
            await add([sample], to: builder, label: "active energy")
        }
        if !data.heartRates.isEmpty {
            let unit = HKUnit.count().unitDivided(by: .minute())
            let samples = data.heartRates.map { point in
                HKQuantitySample(type: HKQuantityType(.heartRate),
                                 quantity: HKQuantity(unit: unit, doubleValue: Double(point.bpm)),
                                 start: point.date, end: point.date, metadata: metadata)
            }
            await add(samples, to: builder, label: "heart rate")
        }
        if #available(iOS 18.0, *), let meters = data.distanceMeters {
            let sample = HKQuantitySample(type: HKQuantityType(.distanceRowing),
                                          quantity: HKQuantity(unit: .meter(), doubleValue: Double(meters)),
                                          start: data.start, end: data.end, metadata: metadata)
            await add([sample], to: builder, label: "rowing distance")
        }

        // Without the external UUID the workout could neither be replaced nor deleted, so this throws.
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: data.end)
        _ = try await builder.finishWorkout()
    }

    /// With partial permission a type may not be writable: log and go on.
    nonisolated private static func add(_ samples: [HKSample], to builder: HKWorkoutBuilder, label: String) async {
        do {
            try await builder.addSamples(samples)
        } catch {
            logger.error("Health \(label, privacy: .public) samples not added: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
