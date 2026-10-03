import Foundation
import SwiftData

/// The on-device store and the repositories built on it. Create one per app and share it.
public struct PoloStore: Sendable {
    let local: LocalStore

    /// - Parameter inMemory: `true` for tests and previews — nothing is written to disk.
    public init(inMemory: Bool = false) throws {
        let schema = Schema(versionedSchema: PoloSchemaV1.self)
        // A unique name keeps parallel in-memory stores (one per test) apart.
        let configuration = inMemory
            ? ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: PoloMigrationPlan.self,
            configurations: configuration
        )
        local = LocalStore(modelContainer: container)
    }

    public var scanLog: SwiftDataScanLogRepository {
        SwiftDataScanLogRepository(store: local)
    }

    public var revocations: SwiftDataRevocationRepository {
        SwiftDataRevocationRepository(store: local)
    }
}
