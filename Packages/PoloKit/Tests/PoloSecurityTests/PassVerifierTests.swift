import CryptoKit
import Foundation
import PoloDomain
import Testing
@testable import PoloSecurity

struct PassVerifierTests {
    let fixture = TokenFixture()

    // MARK: - Allow

    @Test("A freshly presented member pass is allowed with its fields intact")
    func allowsFreshMemberPass() throws {
        let pass = Pass.fixture()
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .allow(pass))
    }

    @Test("A guest pass keeps its sponsor through the round trip")
    func allowsGuestPassWithSponsor() throws {
        let pass = Pass.fixture(kind: .guest(sponsorId: UUID()))
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .allow(pass))
    }

    @Test("Codes one window apart are accepted to absorb clock drift", arguments: [-30.0, 30.0])
    func toleratesOneWindowOfDrift(offset: TimeInterval) throws {
        let pass = Pass.fixture()
        let payload = try fixture.qrPayload(for: pass, at: fixedNow)

        let decision = fixture.verifier.verify(payload, at: fixedNow.addingTimeInterval(offset), revokedPassIds: [])

        #expect(decision == .allow(pass))
    }

    @Test("An unrelated revocation doesn't affect the pass")
    func ignoresOtherRevocations() throws {
        let pass = Pass.fixture()
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: [UUID()]) == .allow(pass))
    }

    // MARK: - Time

    @Test("A code two windows old is a stale screenshot", arguments: [-60.0, 60.0])
    func rejectsStaleCode(offset: TimeInterval) throws {
        let pass = Pass.fixture()
        let payload = try fixture.qrPayload(for: pass, at: fixedNow)

        let decision = fixture.verifier.verify(payload, at: fixedNow.addingTimeInterval(offset), revokedPassIds: [])

        #expect(decision == .deny(.staleCode, pass: pass))
    }

    @Test("A pass is rejected before its validity starts")
    func rejectsNotYetValid() throws {
        let pass = Pass.fixture(validFrom: fixedNow.addingTimeInterval(60))
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.notYetValid, pass: pass))
    }

    @Test("A pass is rejected at and after its expiry")
    func rejectsExpired() throws {
        let pass = Pass.fixture(validUntil: fixedNow)
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.expired, pass: pass))
    }

    @Test("A revoked pass is rejected even with a valid signature")
    func rejectsRevoked() throws {
        let pass = Pass.fixture()
        let payload = try fixture.qrPayload(for: pass)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: [pass.id]) == .deny(.revoked, pass: pass))
    }

    // MARK: - Forgery

    @Test("Altering a single credential byte breaks the issuer signature")
    func rejectsTamperedCredential() throws {
        let token = try PresentationToken(decoding: fixture.qrPayload(for: .fixture()))
        var payload = token.credential.payload
        payload[payload.startIndex + 10] ^= 0x01
        let tampered = PresentationToken(
            credential: SignedCredential(payload: payload, signature: token.credential.signature),
            window: token.window,
            deviceSignature: token.deviceSignature
        )

        let decision = fixture.verifier.verify(tampered.encoded, at: fixedNow, revokedPassIds: [])

        #expect(decision == .deny(.invalidIssuerSignature, pass: nil))
    }

    @Test("A credential signed by someone other than the club is rejected")
    func rejectsForeignIssuer() throws {
        let payload = try fixture.qrPayload(for: .fixture())
        let otherClub = PassVerifier(issuerPublicKey: Curve25519.Signing.PrivateKey().publicKey)

        #expect(otherClub.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.invalidIssuerSignature, pass: nil))
    }

    @Test("A genuine credential presented from another device is rejected")
    func rejectsCopiedCredential() throws {
        let pass = Pass.fixture()
        let credential = try fixture.credential(for: pass)
        let thiefDevice = PassPresenter(deviceKey: Curve25519.Signing.PrivateKey())
        let payload = try thiefDevice.qrPayload(for: credential, at: fixedNow)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.invalidDeviceSignature, pass: pass))
    }

    @Test("Moving a signed code to another window breaks the device signature")
    func rejectsReplayedWindow() throws {
        let pass = Pass.fixture()
        let token = try PresentationToken(decoding: fixture.qrPayload(for: pass))
        let shifted = PresentationToken(
            credential: token.credential,
            window: token.window + 1,
            deviceSignature: token.deviceSignature
        )

        let decision = fixture.verifier.verify(shifted.encoded, at: fixedNow, revokedPassIds: [])

        #expect(decision == .deny(.invalidDeviceSignature, pass: pass))
    }

    // MARK: - Format

    @Test("Garbage input is malformed", arguments: [
        "",
        "hello",
        "https://example.com",
        "PC1.abc",
        "PC1.!!!.!!!.1.!!!",
        "PC1.YQ.YQ.notanumber.YQ",
        "PC1.YQ.YQ.1.YQ.extra",
    ])
    func rejectsMalformed(input: String) {
        #expect(fixture.verifier.verify(input, at: fixedNow, revokedPassIds: []) == .deny(.malformed, pass: nil))
    }

    // MARK: - Club-signed but invalid claims (issuer bug)

    /// Hand-written claim JSON; defaults describe a valid member pass for the fixture device.
    private func claimsJSON(version: Int = 1, kind: String = "member", deviceKey: Data? = nil) -> String {
        let key = (deviceKey ?? fixture.deviceKey.publicKey.rawRepresentation).base64EncodedString()
        let from = fixedNow.addingTimeInterval(-60).timeIntervalSince1970
        let until = fixedNow.addingTimeInterval(60).timeIntervalSince1970
        return """
        {"v":\(version),"pid":"\(UUID())","mid":"\(UUID())","k":"\(kind)","vf":\(from),"vu":\(until),"dk":"\(key)"}
        """
    }

    @Test("Hand-written claims in the expected shape are accepted — guards the helper below")
    func acceptsHandWrittenClaims() throws {
        let payload = try fixture.qrPayload(rawClaims: claimsJSON())

        guard case .allow = fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) else {
            Issue.record("Expected the baseline hand-written claims to be allowed")
            return
        }
    }

    @Test("Club-signed claims that can't be used are malformed", arguments: [
        "not json",
        #"{"v":1}"#,
    ])
    func rejectsUndecodableClaims(raw: String) throws {
        let payload = try fixture.qrPayload(rawClaims: raw)

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.malformed, pass: nil))
    }

    @Test("A guest credential without a sponsor is malformed")
    func rejectsGuestWithoutSponsor() throws {
        let payload = try fixture.qrPayload(rawClaims: claimsJSON(kind: "guest"))

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.malformed, pass: nil))
    }

    @Test("A device key of the wrong length is malformed")
    func rejectsInvalidDeviceKey() throws {
        let payload = try fixture.qrPayload(rawClaims: claimsJSON(deviceKey: Data("abc".utf8)))

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.malformed, pass: nil))
    }

    @Test("A credential with a newer claims version is reported as unsupported")
    func rejectsUnsupportedClaimsVersion() throws {
        let payload = try fixture.qrPayload(rawClaims: claimsJSON(version: 2))

        #expect(fixture.verifier.verify(payload, at: fixedNow, revokedPassIds: []) == .deny(.unsupportedVersion, pass: nil))
    }

    @Test("A code from a newer format version is reported as unsupported")
    func rejectsUnsupportedVersion() throws {
        let payload = try fixture.qrPayload(for: .fixture())
        let futureVersion = "PC2" + payload.dropFirst(3)

        #expect(fixture.verifier.verify(futureVersion, at: fixedNow, revokedPassIds: []) == .deny(.unsupportedVersion, pass: nil))
    }
}
