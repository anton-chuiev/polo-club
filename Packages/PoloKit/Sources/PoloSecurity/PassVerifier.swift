import CryptoKit
import Foundation
import PoloDomain

/// Guard device side: decides ALLOW/DENY fully offline.
/// Needs only the club's public key and the locally cached revocation list — no member secrets.
public struct PassVerifier: PassVerifying {
    private let issuerPublicKey: Curve25519.Signing.PublicKey
    private let window: RotationWindow
    private let skewTolerance: UInt64

    /// - Parameter skewTolerance: how many windows either side of "now" are accepted, to absorb clock drift
    ///   between the member's and the guard's devices.
    public init(
        issuerPublicKey: Curve25519.Signing.PublicKey,
        window: RotationWindow = RotationWindow(),
        skewTolerance: UInt64 = 1
    ) {
        self.issuerPublicKey = issuerPublicKey
        self.window = window
        self.skewTolerance = skewTolerance
    }

    /// Checks run in `DenyReason` order; the first failure wins. Denials past the issuer check carry the pass:
    /// its bytes are club-signed, so the pass is genuine even when this presentation of it isn't acceptable.
    public func verify(_ payload: String, at date: Date, revokedPassIds: Set<UUID>) -> AccessDecision {
        let token: PresentationToken
        do {
            token = try PresentationToken(decoding: payload)
        } catch {
            return .deny(error == .unsupportedVersion ? .unsupportedVersion : .malformed, pass: nil)
        }

        guard issuerPublicKey.isValidSignature(token.credential.signature, for: token.credential.payload) else {
            return .deny(.invalidIssuerSignature, pass: nil)
        }
        // Past this point the bytes are genuinely club-issued, so a failure means a server bug, not an attack.
        guard let claims = try? CredentialClaims.decode(token.credential.payload) else {
            return .deny(.malformed, pass: nil)
        }
        guard claims.version == CredentialClaims.currentVersion else {
            return .deny(.unsupportedVersion, pass: nil)
        }
        guard let pass = claims.pass,
              let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: claims.devicePublicKey)
        else {
            return .deny(.malformed, pass: nil)
        }
        guard deviceKey.isValidSignature(token.deviceSignature, for: token.deviceMessage) else {
            return .deny(.invalidDeviceSignature, pass: pass)
        }

        let current = window.index(at: date)
        let drift = current > token.window ? current - token.window : token.window - current
        guard drift <= skewTolerance else { return .deny(.staleCode, pass: pass) }

        guard date >= pass.validFrom else { return .deny(.notYetValid, pass: pass) }
        guard date < pass.validUntil else { return .deny(.expired, pass: pass) }
        guard revokedPassIds.contains(pass.id) == false else { return .deny(.revoked, pass: pass) }

        return .allow(pass)
    }
}
