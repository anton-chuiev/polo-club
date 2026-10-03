import Foundation
import os
import PoloDomain

/// Fixed instant every test decides at.
let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

struct StubError: Error {}

extension Pass {
    static func fixture(
        id: UUID = UUID(),
        validFrom: Date = now.addingTimeInterval(-86_400),
        validUntil: Date = now.addingTimeInterval(86_400)
    ) -> Pass {
        Pass(id: id, memberId: UUID(), kind: .member, validFrom: validFrom, validUntil: validUntil)
    }
}

extension ScanEvent {
    static func allowed(_ pass: Pass, at date: Date) -> ScanEvent {
        ScanEvent(id: UUID(), passId: pass.id, gateId: "main-gate", scannedAt: date, decision: .allowed)
    }
}

/// Returns a canned decision and records the revocation list it was given.
final class VerifierStub: PassVerifying {
    private let decision: AccessDecision
    private let received = OSAllocatedUnfairLock<Set<UUID>?>(initialState: nil)

    init(_ decision: AccessDecision) {
        self.decision = decision
    }

    var receivedRevocations: Set<UUID>? {
        received.withLock { $0 }
    }

    func verify(_ payload: String, at date: Date, revokedPassIds: Set<UUID>) -> AccessDecision {
        received.withLock { $0 = revokedPassIds }
        return decision
    }
}

struct RevocationsStub: RevocationRepository {
    var result: Result<Set<UUID>, StubError> = .success([])

    func revokedPassIds() async throws -> Set<UUID> {
        try result.get()
    }
}

/// Answers `lastAllowedScan` with a canned entry and records what it was asked.
actor ScanLogStub: ScanLogRepository {
    private let earlierEntry: Result<ScanEvent?, StubError>
    private(set) var queries: [(passId: UUID, after: Date)] = []

    init(earlierEntry: Result<ScanEvent?, StubError> = .success(nil)) {
        self.earlierEntry = earlierEntry
    }

    func lastAllowedScan(passId: UUID, after date: Date) async throws -> ScanEvent? {
        queries.append((passId, date))
        return try earlierEntry.get()
    }

    func record(_ event: ScanEvent) async throws {}
    func recent(limit: Int) async throws -> [ScanLogEntry] { [] }
    func pendingCount() async throws -> Int { 0 }
}
