import SwiftData
import SwiftUI

@main
struct LexoraApp: App {
    private let container: ModelContainer

    init() {
        do {
            let schema = Schema(versionedSchema: LexoraSchemaV1.self)
            let inMemory = ProcessInfo.processInfo.arguments.contains("-ui-testing")
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
            container = try ModelContainer(for: schema, migrationPlan: LexoraMigrationPlan.self,
                                           configurations: [configuration])
        } catch {
            fatalError("Không thể mở kho Lexora: \(error.localizedDescription)")
        }
    }

    var body: some Scene {
        WindowGroup { LibraryView() }
            .modelContainer(container)
    }
}
