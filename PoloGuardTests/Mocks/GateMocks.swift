import Foundation
import PoloData
import PoloDomain

/// Ids and an instant from the PoloKit demo fixtures.
enum Demo {
    static let passId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000001")!
    static let revokedPassId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000003")!
    /// Inside every demo pass's validity interval.
    static let now = ISO8601DateFormatter().date(from: "2026-10-03T10:00:15Z")!
}

struct TestError: Error {}

/// An in-memory scan log. Every recorded scan counts as pending.
actor ScanLogSpy: ScanLogRepository {
    private(set) var recorded: [ScanEvent] = []
    private let fails: Bool
    private let failsReads: Bool

    /// - Parameters:
    ///   - recorded: scans already in the log, oldest first.
    ///   - fails: `record` throws.
    ///   - failsReads: every read throws.
    init(recorded: [ScanEvent] = [], fails: Bool = false, failsReads: Bool = false) {
        self.recorded = recorded
        self.fails = fails
        self.failsReads = failsReads
    }

    func record(_ event: ScanEvent) async throws {
        if fails { throw TestError() }
        recorded.append(event)
    }

    func recent(limit: Int) async throws -> [ScanLogEntry] {
        if failsReads { throw TestError() }
        return recorded.reversed().prefix(limit).map { ScanLogEntry(event: $0, syncState: .pending) }
    }

    func pendingCount() async throws -> Int {
        if failsReads { throw TestError() }
        return recorded.count
    }

    func lastAllowedScan(passId: UUID, after date: Date) async throws -> ScanEvent? {
        if failsReads { throw TestError() }
        return recorded.last { $0.passId == passId && $0.decision == .allowed && $0.scannedAt > date }
    }
}

struct RevocationStub: RevocationRepository {
    var passIds: Set<UUID> = []
    var fails = false

    func revokedPassIds() async throws -> Set<UUID> {
        if fails { throw TestError() }
        return passIds
    }
}

/// Counts calls to a closure dependency.
@MainActor
final class CallCounter {
    private(set) var count = 0

    func record() {
        count += 1
    }
}
