import Foundation
import PoloSecurity

/// `Data` fields travel as base64 strings (the `JSONEncoder` default).
package struct CredentialRequestDTO: Codable, Sendable {
    package let devicePublicKey: Data
}

package struct CredentialDTO: Codable, Sendable {
    package let payload: Data
    package let signature: Data

    package init(_ credential: SignedCredential) {
        payload = credential.payload
        signature = credential.signature
    }

    func toDomain() -> SignedCredential {
        SignedCredential(payload: payload, signature: signature)
    }
}
