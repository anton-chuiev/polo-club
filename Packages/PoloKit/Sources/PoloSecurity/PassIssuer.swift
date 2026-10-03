import CryptoKit
import Foundation
import PoloDomain

/// Server side: signs a pass for a specific device. In the demo it runs inside the mock server.
public struct PassIssuer: Sendable {
    private let signingKey: Curve25519.Signing.PrivateKey

    public init(signingKey: Curve25519.Signing.PrivateKey) {
        self.signingKey = signingKey
    }

    public func issue(pass: Pass, devicePublicKey: Curve25519.Signing.PublicKey) throws -> SignedCredential {
        let payload = try CredentialClaims(pass: pass, devicePublicKey: devicePublicKey.rawRepresentation).encoded()
        let signature = try signingKey.signature(for: payload)
        return SignedCredential(payload: payload, signature: signature)
    }
}
