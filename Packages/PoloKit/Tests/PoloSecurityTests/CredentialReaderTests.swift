import CryptoKit
import Foundation
import PoloDomain
import Testing
@testable import PoloSecurity

struct CredentialReaderTests {
    let fixture = TokenFixture()

    @Test("A club-signed credential yields its pass")
    func readsPass() throws {
        let pass = Pass.fixture(kind: .guest(sponsorId: UUID()))
        let credential = try fixture.credential(for: pass)

        #expect(try credential.pass(verifiedWith: fixture.issuerKey.publicKey) == pass)
    }

    @Test("A credential signed by another key is rejected")
    func rejectsForeignIssuer() throws {
        let credential = try fixture.credential(for: .fixture())

        #expect(throws: CredentialReadError.invalidIssuerSignature) {
            try credential.pass(verifiedWith: Curve25519.Signing.PrivateKey().publicKey)
        }
    }

    @Test("Edited claim bytes break the issuer signature")
    func rejectsTamperedPayload() throws {
        let credential = try fixture.credential(for: .fixture())
        var payload = credential.payload
        payload[payload.startIndex] ^= 0x01
        let tampered = SignedCredential(payload: payload, signature: credential.signature)

        #expect(throws: CredentialReadError.invalidIssuerSignature) {
            try tampered.pass(verifiedWith: fixture.issuerKey.publicKey)
        }
    }

    @Test("Club-signed bytes that aren't claims are malformed")
    func rejectsUndecodableClaims() throws {
        let payload = Data(#"{"hello":"world"}"#.utf8)
        let credential = SignedCredential(payload: payload, signature: try fixture.issuerKey.signature(for: payload))

        #expect(throws: CredentialReadError.malformed) {
            try credential.pass(verifiedWith: fixture.issuerKey.publicKey)
        }
    }

    @Test("Claims from a newer issuer are an unsupported version")
    func rejectsNewerVersion() throws {
        let claims = CredentialClaims(pass: .fixture(), devicePublicKey: fixture.deviceKey.publicKey.rawRepresentation)
        var json = try #require(JSONSerialization.jsonObject(with: claims.encoded()) as? [String: Any])
        json["v"] = 2
        let payload = try JSONSerialization.data(withJSONObject: json)
        let credential = SignedCredential(payload: payload, signature: try fixture.issuerKey.signature(for: payload))

        #expect(throws: CredentialReadError.unsupportedVersion) {
            try credential.pass(verifiedWith: fixture.issuerKey.publicKey)
        }
    }
}
