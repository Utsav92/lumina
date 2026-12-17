import SwiftData

/// Add LuminaSchemaV2 here together with a MigrationStage when the model changes.
enum LuminaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LuminaSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
