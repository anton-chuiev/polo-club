import CryptoKit
import Foundation
import PoloDomain

public enum CredentialReadError: Error, Equatable, Sendable {
    /// The bytes weren't signed by the club — a corrupted or tampered cache.
    case invalidIssuerSignature
    /// Club-signed, but the claims don't decode (a server bug).
    case malformed
    /// Claims written by a newer issuer than this app understands.
    case unsupportedVersion
}

extension SignedCredential {
    /// Member device side: the pass inside this credential, for showing it on the card.
    /// Checks the issuer signature first, so a tampered cache can't show made-up dates.
    public func pass(verifiedWith issuerPublicKey: Curve25519.Signing.PublicKey) throws(CredentialReadError) -> Pass {
        guard issuerPublicKey.isValidSignature(signature, for: payload) else { throw .invalidIssuerSignature }
        guard let claims = try? CredentialClaims.decode(payload) else { throw .malformed }
        guard claims.version == CredentialClaims.currentVersion else { throw .unsupportedVersion }
        guard let pass = claims.pass else { throw .malformed }
        return pass
    }
}
