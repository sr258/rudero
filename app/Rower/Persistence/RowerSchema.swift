import SwiftData

/// Version 1 of the store (NFR-18, ADR 0002). Later model changes add a new versioned schema
/// and a migration stage instead of changing this schema.
enum RowerSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [Workout.self] }
}

/// Version 2 (S06, ADR 0006): adds `SavedPlan`; `Workout` is the unchanged V1 class.
enum RowerSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    static var models: [any PersistentModel.Type] { [RowerSchemaV1.Workout.self, RowerSchemaV2.SavedPlan.self] }
}

/// Version 3 (S09e, ADR 0007): `Workout` gains the optional cooldown columns; `SavedPlan` is the
/// unchanged V2 class.
enum RowerSchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    static var models: [any PersistentModel.Type] { [RowerSchemaV3.Workout.self, RowerSchemaV2.SavedPlan.self] }
}

/// Version 4 (S09b, ADR 0008): `Workout` gains the optional calorie estimate columns; `SavedPlan`
/// is the unchanged V2 class.
enum RowerSchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    static var models: [any PersistentModel.Type] { [RowerSchemaV4.Workout.self, RowerSchemaV2.SavedPlan.self] }
}

enum RowerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [RowerSchemaV1.self, RowerSchemaV2.self, RowerSchemaV3.self, RowerSchemaV4.self] }
    /// V1 → V2 only adds an entity, V2 → V3 and V3 → V4 only add optional attributes: all lightweight,
    /// no data changes.
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: RowerSchemaV1.self, toVersion: RowerSchemaV2.self),
         .lightweight(fromVersion: RowerSchemaV2.self, toVersion: RowerSchemaV3.self),
         .lightweight(fromVersion: RowerSchemaV3.self, toVersion: RowerSchemaV4.self)]
    }
}

/// The current workout model.
typealias Workout = RowerSchemaV4.Workout
/// The current saved plan model.
typealias SavedPlan = RowerSchemaV2.SavedPlan
