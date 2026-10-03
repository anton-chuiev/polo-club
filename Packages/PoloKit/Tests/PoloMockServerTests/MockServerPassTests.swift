import CryptoKit
import Foundation
import PoloData
import PoloDomain
import PoloSecurity
import Testing
@testable import PoloMockServer

struct MockServerPassTests {
    let server = MockServer()

    @Test("An issued credential is accepted by a guard holding only the club public key")
    func issuesVerifiableCredential() async throws {
        let deviceKey = Curve25519.Signing.PrivateKey()
        let body = #"{"devicePublicKey":"\#(deviceKey.publicKey.rawRepresentation.base64EncodedString())"}"#

        let response = try await server.send("POST", "/passes/credential", token: Demo.memberToken, json: body)

        let dto = try response.decoded(CredentialDTO.self)
        let credential = SignedCredential(payload: dto.payload, signature: dto.signature)
        let qr = try PassPresenter(deviceKey: deviceKey).qrPayload(for: credential, at: Demo.now)
        let decision = PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey)
            .verify(qr, at: Demo.now, revokedPassIds: [])
        guard case .allow(let pass) = decision else {
            Issue.record("Expected allow, got \(decision)")
            return
        }
        #expect(pass.id == Demo.passId)
        #expect(pass.memberId == Demo.memberId)
    }

    @Test("A device key that isn't a Curve25519 public key is a bad request")
    func rejectsInvalidDeviceKey() async throws {
        let body = #"{"devicePublicKey":"\#(Data([1, 2, 3]).base64EncodedString())"}"#

        let response = try await server.send("POST", "/passes/credential", token: Demo.memberToken, json: body)

        #expect(response.status == 400)
    }

    @Test("The demo issuer key's public half is the one the apps bundle")
    func demoIssuerKeyMatchesBundledPublicKey() {
        #expect(DemoIssuerKey.privateKey.publicKey.rawRepresentation == ClubKeys.demoIssuerPublicKey.rawRepresentation)
    }
}
