import Foundation
import PoloDomain
import SwiftData

/// Version 1 of the on-device store. Later versions add a new `VersionedSchema` and a migration stage.
enum PoloSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [ScanEventRecord.self, RevokedPassRecord.self, SyncCursorRecord.self]
    }

    /// One gate scan. Append-only: after insert only `syncedAt` changes.
    /// Records with `syncedAt == nil` are the outbox.
    @Model
    final class ScanEventRecord {
        /// The idempotency key the server dedups uploads by.
        @Attribute(.unique) var id: UUID
        var passId: UUID?
        var gateId: String
        var scannedAt: Date
        var decision: ScanDecision
        var syncedAt: Date?

        init(_ event: ScanEvent) {
            id = event.id
            passId = event.passId
            gateId = event.gateId
            scannedAt = event.scannedAt
            decision = event.decision
            syncedAt = nil
        }

        var event: ScanEvent {
            ScanEvent(id: id, passId: passId, gateId: gateId, scannedAt: scannedAt, decision: decision)
        }

        var logEntry: ScanLogEntry {
            ScanLogEntry(event: event, syncState: syncedAt.map { .synced(at: $0) } ?? .pending)
        }
    }

    @Model
    final class RevokedPassRecord {
        @Attribute(.unique) var passId: UUID

        init(passId: UUID) {
            self.passId = passId
        }
    }

    /// A single row: the server revocation cursor the next pull starts from.
    @Model
    final class SyncCursorRecord {
        var revocationCursor: Int

        init(revocationCursor: Int) {
            self.revocationCursor = revocationCursor
        }
    }
}

typealias ScanEventRecord = PoloSchemaV1.ScanEventRecord
typealias RevokedPassRecord = PoloSchemaV1.RevokedPassRecord
typealias SyncCursorRecord = PoloSchemaV1.SyncCursorRecord

enum PoloMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [PoloSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
