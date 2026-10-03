import Foundation

/// The gate's rules in one place: the pass check against the cached revocation list,
/// then anti-passback against the local scan log.
/// Everything it reads is on the device, so a decision never waits on the network.
public struct GateDecision: Sendable {
    private let verifier: any PassVerifying
    private let revocations: any RevocationRepository
    private let scanLog: any ScanLogRepository
    private let reentryWindow: TimeInterval

    /// - Parameter reentryWindow: how long after an allowed entry the same pass is refused again.
    public init(
        verifier: any PassVerifying,
        revocations: any RevocationRepository,
        scanLog: any ScanLogRepository,
        reentryWindow: TimeInterval = 10 * 60
    ) {
        self.verifier = verifier
        self.revocations = revocations
        self.scanLog = scanLog
        self.reentryWindow = reentryWindow
    }

    public func decide(payload: String, at date: Date) async throws(GateDecisionError) -> GateVerdict {
        let revokedPassIds = try await loadRevokedPassIds()
        return try await applyAntiPassback(to: verifier.verify(payload, at: date, revokedPassIds: revokedPassIds), at: date)
    }

    private func loadRevokedPassIds() async throws(GateDecisionError) -> Set<UUID> {
        do {
            return try await revocations.revokedPassIds()
        } catch {
            throw .localDataUnavailable
        }
    }

    private func applyAntiPassback(to decision: AccessDecision, at date: Date) async throws(GateDecisionError) -> GateVerdict {
        guard case .allow(let pass) = decision else { return GateVerdict(decision: decision) }
        let earlierEntry: ScanEvent?
        do {
            earlierEntry = try await scanLog.lastAllowedScan(passId: pass.id, after: date.addingTimeInterval(-reentryWindow))
        } catch {
            throw .localDataUnavailable
        }
        guard let earlierEntry else { return GateVerdict(decision: decision) }
        return GateVerdict(decision: .deny(.alreadyEntered, pass: pass), earlierEntry: earlierEntry)
    }
}

public struct GateVerdict: Hashable, Sendable {
    public let decision: AccessDecision
    /// For an `alreadyEntered` denial: the earlier allowed scan, so the guard can see when it happened.
    public let earlierEntry: ScanEvent?

    public init(decision: AccessDecision, earlierEntry: ScanEvent? = nil) {
        self.decision = decision
        self.earlierEntry = earlierEntry
    }
}

public enum GateDecisionError: Error, Equatable, Sendable {
    /// The revocation list or the scan log couldn't be read. The gate fails closed: no decision is made.
    case localDataUnavailable
}
