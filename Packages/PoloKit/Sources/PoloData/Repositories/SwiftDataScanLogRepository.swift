import Foundation
import PoloDomain

public struct SwiftDataScanLogRepository: ScanLogRepository {
    let store: LocalStore

    public func record(_ event: ScanEvent) async throws {
        try await store.insertIfAbsent(event)
    }

    public func recent(limit: Int) async throws -> [ScanLogEntry] {
        try await store.recentScans(limit: limit)
    }

    public func pendingCount() async throws -> Int {
        try await store.pendingCount()
    }

    public func lastAllowedScan(passId: UUID, after date: Date) async throws -> ScanEvent? {
        try await store.lastAllowedScan(passId: passId, after: date)
    }
}
