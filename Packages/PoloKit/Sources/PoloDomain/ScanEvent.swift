import Foundation

/// One gate scan, recorded on the guard device first and uploaded later.
/// `id` doubles as the idempotency key, so re-uploading the same event is harmless.
public struct ScanEvent: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// `nil` when no genuine pass could be read from the code (damaged or forged).
    public let passId: UUID?
    public let gateId: String
    public let scannedAt: Date
    public let decision: ScanDecision

    public init(id: UUID, passId: UUID?, gateId: String, scannedAt: Date, decision: ScanDecision) {
        self.id = id
        self.passId = passId
        self.gateId = gateId
        self.scannedAt = scannedAt
        self.decision = decision
    }
}

/// What the gate decided, without the pass itself (the log only needs the outcome).
public enum ScanDecision: Hashable, Codable, Sendable {
    case allowed
    case denied(DenyReason)
}

extension ScanDecision {
    public init(_ decision: AccessDecision) {
        switch decision {
        case .allow: self = .allowed
        case .deny(let reason, _): self = .denied(reason)
        }
    }
}
