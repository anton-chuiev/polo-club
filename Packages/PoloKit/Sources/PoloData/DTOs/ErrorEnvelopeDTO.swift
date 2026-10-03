import Foundation

/// `{ "error": { "code": "otp_invalid", "message": "…" } }`
package struct ErrorEnvelopeDTO: Codable, Sendable {
    package struct Body: Codable, Sendable {
        package let code: String
        package let message: String
    }

    package let error: Body

    package init(code: String, message: String) {
        error = Body(code: code, message: message)
    }
}
