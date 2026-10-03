import Foundation

package struct OTPRequestDTO: Codable, Sendable {
    package let phone: String
}

package struct OTPVerifyRequestDTO: Codable, Sendable {
    package let phone: String
    package let code: String
}

package struct MemberSessionDTO: Codable, Sendable {
    package let token: String
    package let memberId: UUID

    package init(token: String, memberId: UUID) {
        self.token = token
        self.memberId = memberId
    }

    func toDomain() -> MemberSession {
        MemberSession(token: token, memberId: memberId)
    }
}

package struct GuardSessionRequestDTO: Codable, Sendable {
    package let gateId: String
    package let pin: String
}

package struct GuardSessionDTO: Codable, Sendable {
    package let token: String
    package let gateId: String

    package init(token: String, gateId: String) {
        self.token = token
        self.gateId = gateId
    }

    func toDomain() -> GuardSession {
        GuardSession(token: token, gateId: gateId)
    }
}
