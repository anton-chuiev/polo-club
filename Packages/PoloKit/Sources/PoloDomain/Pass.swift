import Foundation

/// An entitlement to enter the club grounds within a validity interval.
public struct Pass: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let memberId: UUID
    public let kind: PassKind
    public let validFrom: Date
    public let validUntil: Date

    public init(id: UUID, memberId: UUID, kind: PassKind, validFrom: Date, validUntil: Date) {
        self.id = id
        self.memberId = memberId
        self.kind = kind
        self.validFrom = validFrom
        self.validUntil = validUntil
    }
}

public enum PassKind: Hashable, Codable, Sendable {
    case member
    /// A date-bound pass for a guest; `sponsorId` is the member who vouched for them.
    case guest(sponsorId: UUID)
}
