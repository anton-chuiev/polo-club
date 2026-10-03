import Foundation
import PoloDomain
import SwiftData

/// Owns the store's `ModelContext`. Every read and write goes through this actor, and only domain
/// values leave it, so neither the context nor a model instance ever crosses an isolation boundary.
@ModelActor
actor LocalStore {
    // MARK: - Scan log

    func insertIfAbsent(_ event: ScanEvent) throws {
        let id = event.id
        var descriptor = FetchDescriptor<ScanEventRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        // An upsert on the unique id would reset `syncedAt`, so an existing record is left untouched.
        guard try modelContext.fetchCount(descriptor) == 0 else { return }
        modelContext.insert(ScanEventRecord(event))
        try modelContext.save()
    }

    func recentScans(limit: Int) throws -> [ScanLogEntry] {
        var descriptor = FetchDescriptor<ScanEventRecord>(sortBy: [SortDescriptor(\.scannedAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map(\.logEntry)
    }

    func pendingCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<ScanEventRecord>(predicate: #Predicate { $0.syncedAt == nil }))
    }

    /// Scans of one pass are few, so the allowed ones are picked in memory: a predicate can't look inside
    /// the Codable `decision`.
    func lastAllowedScan(passId: UUID, after date: Date) throws -> ScanEvent? {
        let descriptor = FetchDescriptor<ScanEventRecord>(
            predicate: #Predicate { $0.passId == passId && $0.scannedAt > date },
            sortBy: [SortDescriptor(\.scannedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor).first { $0.decision == .allowed }?.event
    }

    /// Oldest first, so the server receives scans in the order they happened.
    func pendingScans(limit: Int) throws -> [ScanEvent] {
        var descriptor = FetchDescriptor<ScanEventRecord>(
            predicate: #Predicate { $0.syncedAt == nil },
            sortBy: [SortDescriptor(\.scannedAt)]
        )
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map(\.event)
    }

    func markSynced(_ ids: Set<UUID>, at date: Date) throws {
        for record in try scans(withIds: ids) {
            record.syncedAt = date
        }
        try modelContext.save()
    }

    private func scans(withIds ids: Set<UUID>) throws -> [ScanEventRecord] {
        let ids = Array(ids)
        return try modelContext.fetch(FetchDescriptor<ScanEventRecord>(predicate: #Predicate { ids.contains($0.id) }))
    }

    // MARK: - Revocations

    func revokedPassIds() throws -> Set<UUID> {
        Set(try modelContext.fetch(FetchDescriptor<RevokedPassRecord>()).map(\.passId))
    }

    func revocationCursor() throws -> Int {
        try cursorRecord()?.revocationCursor ?? 0
    }

    /// Makes the stored set exactly `passIds` and stores `cursor`, in one save.
    func replaceRevocations(with passIds: Set<UUID>, cursor: Int) throws {
        let existing = try modelContext.fetch(FetchDescriptor<RevokedPassRecord>())
        for record in existing where !passIds.contains(record.passId) {
            modelContext.delete(record)
        }
        let stored = Set(existing.map(\.passId))
        for passId in passIds.subtracting(stored) {
            modelContext.insert(RevokedPassRecord(passId: passId))
        }
        if let record = try cursorRecord() {
            record.revocationCursor = cursor
        } else {
            modelContext.insert(SyncCursorRecord(revocationCursor: cursor))
        }
        try modelContext.save()
    }

    private func cursorRecord() throws -> SyncCursorRecord? {
        var descriptor = FetchDescriptor<SyncCursorRecord>()
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
