import CryptoKit
import Foundation
import PoloDomain
@testable import PoloSecurity

/// Fixed instant in the middle of a 30s window: 1_800_000_000 is a window boundary, +15s puts us mid-window.
let fixedNow = Date(timeIntervalSince1970: 1_800_000_015)

extension Pass {
    static func fixture(
        id: UUID = UUID(),
        memberId: UUID = UUID(),
        kind: PassKind = .member,
        validFrom: Date = fixedNow.addingTimeInterval(-86_400),
        validUntil: Date = fixedNow.addingTimeInterval(86_400)
    ) -> Pass {
        Pass(id: id, memberId: memberId, kind: kind, validFrom: validFrom, validUntil: validUntil)
    }
}

/// One club issuer + one member device, wired the way production uses them.
struct TokenFixture {
    let issuerKey = Curve25519.Signing.PrivateKey()
    let deviceKey = Curve25519.Signing.PrivateKey()

    var verifier: PassVerifier {
        PassVerifier(issuerPublicKey: issuerKey.publicKey)
    }

    func credential(for pass: Pass) throws -> SignedCredential {
        try PassIssuer(signingKey: issuerKey).issue(pass: pass, devicePublicKey: deviceKey.publicKey)
    }

    /// Club-signed, device-signed payload around arbitrary claim bytes — simulates a buggy issuer.
    func qrPayload(rawClaims: String, at date: Date = fixedNow) throws -> String {
        let payload = Data(rawClaims.utf8)
        let credential = SignedCredential(payload: payload, signature: try issuerKey.signature(for: payload))
        return try PassPresenter(deviceKey: deviceKey).qrPayload(for: credential, at: date)
    }

    /// QR payload presented by the bound device at `date`.
    func qrPayload(for pass: Pass, at date: Date = fixedNow) throws -> String {
        try PassPresenter(deviceKey: deviceKey).qrPayload(for: credential(for: pass), at: date)
    }
}
