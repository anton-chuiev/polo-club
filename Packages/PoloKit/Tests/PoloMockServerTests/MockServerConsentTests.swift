import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMockServer

struct MockServerConsentTests {
    let server = MockServer()

    func accept(version: Int = 2, _ purposes: [String]) async throws -> MockResponse {
        let list = purposes.map { #""\#($0)""# }.joined(separator: ",")
        return try await server.send(
            "PUT", "/members/me/consent", token: Demo.memberToken,
            json: #"{"version":\#(version),"grantedPurposes":[\#(list)]}"#
        )
    }

    @Test("The demo policy is public, at version 2, and requires access control only")
    func servesDemoPolicy() async throws {
        let response = try await server.send("GET", "/consent/policy")

        let policy = try response.decoded(ConsentPolicyDTO.self).toDomain()
        #expect(policy.version == 2)
        #expect(policy.requiredPurposes == [.accessControl])
        #expect(Set(policy.items.map(\.purpose)) == Set(ConsentPurpose.allCases))
    }

    @Test("A member without consent gets a 404")
    func noConsentYet() async throws {
        let response = try await server.send("GET", "/members/me/consent", token: Demo.memberToken)

        #expect(response.status == 404)
        #expect(response.errorCode == "consent_not_found")
    }

    @Test("An accepted consent is stored and returned to the member")
    func storesAcceptedConsent() async throws {
        let accepted = try await accept(["accessControl", "clubUpdates"])
        let stored = try await server.send("GET", "/members/me/consent", token: Demo.memberToken)

        #expect(accepted.status == 200)
        let record = try stored.decoded(ConsentRecordDTO.self).toDomain()
        #expect(record.version == 2)
        #expect(record.grantedPurposes == [.accessControl, .clubUpdates])
    }

    @Test("Agreeing to an outdated version is a conflict")
    func rejectsOutdatedVersion() async throws {
        await server.bumpConsentPolicyVersion()

        let response = try await accept(version: 2, ["accessControl"])

        #expect(response.status == 409)
        #expect(response.errorCode == "consent_version_outdated")
    }

    @Test("A choice without a required purpose is recorded as a withdrawal")
    func recordsWithdrawal() async throws {
        _ = try await accept(["accessControl", "clubUpdates"])

        let response = try await accept(["clubUpdates"])
        let latest = try await server.send("GET", "/members/me/consent", token: Demo.memberToken)
            .decoded(ConsentRecordDTO.self).toDomain()

        #expect(response.status == 200)
        #expect(latest.grantedPurposes == [.clubUpdates])
        #expect(await server.consents[Demo.memberId]?.map(\.grantedPurposes) == [[.accessControl, .clubUpdates], [.clubUpdates]])
    }

    @Test("An unknown purpose is a bad request")
    func rejectsUnknownPurpose() async throws {
        let response = try await accept(["accessControl", "telepathy"])

        #expect(response.status == 400)
    }

    @Test("A new policy version keeps the text and asks for consent again")
    func bumpedVersion() async throws {
        _ = try await accept(["accessControl"])
        await server.bumpConsentPolicyVersion()

        let policy = try await server.send("GET", "/consent/policy").decoded(ConsentPolicyDTO.self).toDomain()
        let record = try await server.send("GET", "/members/me/consent", token: Demo.memberToken)
            .decoded(ConsentRecordDTO.self).toDomain()

        #expect(policy.version == 3)
        #expect(policy.items == MockSeed.demo.consentPolicy.items)
        #expect(!policy.isSatisfied(by: record))
    }

    @Test("Consent is a member endpoint", arguments: [("GET", nil as String?), ("PUT", Demo.guardToken)])
    func memberOnly(method: String, token: String?) async throws {
        let response = try await server.send(method, "/members/me/consent", token: token, json: #"{"version":2,"grantedPurposes":[]}"#)

        #expect(response.status == (token == nil ? 401 : 403))
    }
}
