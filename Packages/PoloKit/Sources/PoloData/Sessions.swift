import Foundation

/// Result of a member's OTP sign-in.
public struct MemberSession: Hashable, Sendable {
    public let token: String
    public let memberId: UUID

    public init(token: String, memberId: UUID) {
        self.token = token
        self.memberId = memberId
    }
}

/// Result of a guard signing in at a gate.
public struct GuardSession: Hashable, Sendable {
    public let token: String
    public let gateId: String

    public init(token: String, gateId: String) {
        self.token = token
        self.gateId = gateId
    }
}

/// Server verdict on an uploaded batch of scan events. Both lists mean "stored" —
/// `duplicates` were already there from an earlier upload, so the outbox can drop them too.
public struct ScanUploadResult: Hashable, Sendable {
    public let accepted: Set<UUID>
    public let duplicates: Set<UUID>

    public init(accepted: Set<UUID>, duplicates: Set<UUID>) {
        self.accepted = accepted
        self.duplicates = duplicates
    }
}
