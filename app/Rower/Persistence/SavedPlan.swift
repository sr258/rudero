import Foundation
import SwiftData

/// Kind of a saved plan; S07 adds `program`.
enum SavedPlanKind: String, Sendable {
    case intervals
}

extension RowerSchemaV2 {
    /// A workout plan from the user's library (UC-10 AC2). ADR 0002: every property has a
    /// default, no unique constraints, no relationships (CloudKit stays possible).
    @Model final class SavedPlan {
        var id = UUID()
        /// `SavedPlanKind` raw value.
        var kindRaw = SavedPlanKind.intervals.rawValue
        var name = ""
        /// JSON of the plan (`IntervalWorkout` for `intervals`).
        var planData: Data?
        var createdAt = Date.distantPast
        var updatedAt = Date.distantPast

        init() {}
    }
}
