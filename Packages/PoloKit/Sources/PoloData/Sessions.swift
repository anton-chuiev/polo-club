import Foundation

/// The credentials of a signed-in session. The access token's lifetime is the server's business:
/// the client learns it has expired only from a 401.
public struct AuthTokens: Hashable, Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String

    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}

/// Result of a member's OTP sign-in. Codable so the app can keep it in the Keychain.
public struct MemberSession: Hashable, Codable, Sendable {
    public let tokens: AuthTokens
    public let memberId: UUID

    public init(tokens: AuthTokens, memberId: UUID) {
        self.tokens = tokens
        self.memberId = memberId
    }
}

/// Result of a guard signing in at a gate. Codable so the app can keep it in the Keychain.
public struct GuardSession: Hashable, Codable, Sendable {
    public let tokens: AuthTokens
    public let gateId: String

    public init(tokens: AuthTokens, gateId: String) {
        self.tokens = tokens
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
