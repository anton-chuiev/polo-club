import Foundation

/// The guard device's scan log. Writes are local only — uploading is the sync engine's job.
public protocol ScanLogRepository: Sendable {
    /// Stores the scan durably. Recording an event id that is already stored does nothing.
    func record(_ event: ScanEvent) async throws
    /// Newest first.
    func recent(limit: Int) async throws -> [ScanLogEntry]
    func pendingCount() async throws -> Int
    /// The newest allowed scan of `passId` after `date`, if any — what anti-passback checks against.
    func lastAllowedScan(passId: UUID, after date: Date) async throws -> ScanEvent?
}

/// The locally cached revocation list the gate checks passes against, fully offline.
public protocol RevocationRepository: Sendable {
    func revokedPassIds() async throws -> Set<UUID>
}
