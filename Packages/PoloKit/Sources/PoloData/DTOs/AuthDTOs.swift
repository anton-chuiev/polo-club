import Foundation

package struct OTPRequestDTO: Codable, Sendable {
    package let phone: String
}

package struct OTPVerifyRequestDTO: Codable, Sendable {
    package let phone: String
    package let code: String
}

package struct RefreshRequestDTO: Codable, Sendable {
    package let refreshToken: String
}

package struct AuthTokensDTO: Codable, Sendable {
    package let accessToken: String
    package let refreshToken: String

    package init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }

    func toDomain() -> AuthTokens {
        AuthTokens(accessToken: accessToken, refreshToken: refreshToken)
    }
}

package struct MemberSessionDTO: Codable, Sendable {
    package let accessToken: String
    package let refreshToken: String
    package let memberId: UUID

    package init(tokens: AuthTokensDTO, memberId: UUID) {
        accessToken = tokens.accessToken
        refreshToken = tokens.refreshToken
        self.memberId = memberId
    }

    func toDomain() -> MemberSession {
        MemberSession(tokens: AuthTokens(accessToken: accessToken, refreshToken: refreshToken), memberId: memberId)
    }
}

package struct GuardSessionRequestDTO: Codable, Sendable {
    package let gateId: String
    package let pin: String
}

package struct GuardSessionDTO: Codable, Sendable {
    package let accessToken: String
    package let refreshToken: String
    package let gateId: String

    package init(tokens: AuthTokensDTO, gateId: String) {
        accessToken = tokens.accessToken
        refreshToken = tokens.refreshToken
        self.gateId = gateId
    }

    func toDomain() -> GuardSession {
        GuardSession(tokens: AuthTokens(accessToken: accessToken, refreshToken: refreshToken), gateId: gateId)
    }
}
