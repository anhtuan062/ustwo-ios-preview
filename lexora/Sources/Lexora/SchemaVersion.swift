import SwiftData

enum LexoraSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [CaptureRecord.self, LexemeRecord.self, SenseRecord.self, SentenceRecord.self,
         ExampleLinkRecord.self, PronunciationRecord.self, MediaRecord.self,
         EnrichmentRecord.self, JobRecord.self]
    }
}

enum LexoraMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LexoraSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
