import Foundation
import RowerKit

/// Write permission for Apple Health workouts (UC-22). The app never reads Health data.
enum HealthAuthorization: Sendable {
    case notDetermined, denied, authorized
}

/// Writes and deletes workouts in Apple Health. The external UUID of every object is the workout id.
@MainActor protocol HealthWriter: AnyObject {
    var isAvailable: Bool { get }
    /// Reads the current permission off the main thread (NFR-24, S09c Decision 13).
    func authorization() async -> HealthAuthorization
    /// Throws when the request itself fails; the caller must not turn the setting on then.
    func requestAuthorization() async throws -> HealthAuthorization
    /// Idempotent: replaces whatever was written before for `id`.
    func write(id: UUID, data: HealthWorkoutData) async throws
    func delete(id: UUID) async throws
}

/// The Mac and devices without Health (UC-22 AC3): the Health UI is hidden, nothing is written.
@MainActor final class UnavailableHealthWriter: HealthWriter {
    var isAvailable: Bool { false }
    func authorization() async -> HealthAuthorization { .notDetermined }
    func requestAuthorization() async throws -> HealthAuthorization { .notDetermined }
    func write(id: UUID, data: HealthWorkoutData) async throws {}
    func delete(id: UUID) async throws {}
}

#if DEBUG
/// In-memory writer for tests, previews, the gallery and the `-health` launch argument.
@MainActor final class FakeHealthWriter: HealthWriter {
    struct FakeError: Error {}

    var isAvailable: Bool
    var status: HealthAuthorization
    /// What `requestAuthorization()` grants; it also becomes the new `status`.
    var authorizationResult: HealthAuthorization
    /// When set, `requestAuthorization`, `write` and `delete` throw it.
    var error: Error?
    private(set) var writes: [(id: UUID, data: HealthWorkoutData)] = []
    private(set) var deletes: [UUID] = []
    private(set) var authorizationRequests = 0
    /// Calls of `authorization()`; `HealthSync.init` must not make any (S09c Decision 13).
    private(set) var authorizationReads = 0

    init(isAvailable: Bool = true, status: HealthAuthorization = .notDetermined,
         authorizationResult: HealthAuthorization = .authorized) {
        self.isAvailable = isAvailable
        self.status = status
        self.authorizationResult = authorizationResult
    }

    func authorization() async -> HealthAuthorization {
        authorizationReads += 1
        return status
    }

    func requestAuthorization() async throws -> HealthAuthorization {
        authorizationRequests += 1
        if let error { throw error }
        status = authorizationResult
        return status
    }

    func write(id: UUID, data: HealthWorkoutData) async throws {
        if let error { throw error }
        writes.append((id, data))
    }

    func delete(id: UUID) async throws {
        if let error { throw error }
        deletes.append(id)
    }
}
#endif
