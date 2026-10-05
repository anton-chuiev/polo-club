import CryptoKit
import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMockServer

struct MockServerPrivacyTests {
    /// 3 Oct 2026, 12:00 at the club.
    let server = MockServer(now: { Demo.now })
    let deviceKey = Curve25519.Signing.PrivateKey()

    func consent(_ purposes: [String], token: String = Demo.memberToken) async throws -> MockResponse {
        let list = purposes.map { #""\#($0)""# }.joined(separator: ",")
        return try await server.send("PUT", "/members/me/consent", token: token, json: #"{"version":2,"grantedPurposes":[\#(list)]}"#)
    }

    func credential(token: String = Demo.memberToken) async throws -> MockResponse {
        let key = deviceKey.publicKey.rawRepresentation.base64EncodedString()
        return try await server.send("POST", "/passes/credential", token: token, json: #"{"devicePublicKey":"\#(key)"}"#)
    }

    func sponsor(_ name: String, on day: String) async throws -> SponsorshipDTO {
        let key = deviceKey.publicKey.rawRepresentation.base64EncodedString()
        return try await server.send(
            "POST", "/sponsorships", token: Demo.memberToken,
            json: #"{"guestName":"\#(name)","visitDate":"\#(day)","devicePublicKey":"\#(key)"}"#
        ).decoded(SponsorshipDTO.self)
    }

    func uploadScan(passId: UUID) async throws {
        let event = #"{"id":"\#(UUID().uuidString)","passId":"\#(passId.uuidString)","gateId":"main-gate","scannedAt":"2026-10-03T09:00:00Z","decision":"allowed"}"#
        _ = try await server.send("POST", "/scan-events", token: Demo.guardToken, json: #"{"events":[\#(event)]}"#)
    }

    func export(token: String = Demo.memberToken) async throws -> [String: Any] {
        let response = try await server.send("GET", "/members/me/export", token: token)
        #expect(response.status == 200)
        return try #require(JSONSerialization.jsonObject(with: response.body) as? [String: Any])
    }

    var revokedPassIds: Set<UUID> {
        get async { Set(await server.revocations.map(\.passId)) }
    }

    // MARK: - Withdrawal

    @Test("Withdrawing club access revokes the member's pass")
    func withdrawalRevokesPass() async throws {
        _ = try await consent(["accessControl"])

        _ = try await consent([])

        #expect(await revokedPassIds.contains(Demo.passId))
        #expect(try await credential().status == 404)
    }

    @Test("Withdrawing club access cancels guests whose visit hasn't ended and revokes their passes")
    func withdrawalCancelsUnfinishedGuests() async throws {
        _ = try await sponsor("Today", on: "2026-10-03")
        _ = try await sponsor("Upcoming", on: "2026-10-12")

        _ = try await consent(["clubUpdates"])

        let guests = await server.sponsorships
        let revoked = await revokedPassIds
        #expect(guests.count == 2)
        #expect(guests.allSatisfy { $0.isCancelled })
        #expect(Set(guests.map(\.sponsorship.pass.id)).isSubset(of: revoked))
    }

    @Test("Agreeing again after a withdrawal issues a fresh pass with the same validity")
    func regrantIssuesFreshPass() async throws {
        _ = try await consent([])

        _ = try await consent(["accessControl"])

        #expect(try await credential().status == 200)
        let passes = await server.passes.filter { $0.memberId == Demo.memberId }
        let fresh = try #require(passes.last)
        let old = try #require(passes.first)
        #expect(passes.count == 2)
        #expect(fresh.id != Demo.passId)
        #expect(fresh.validFrom == old.validFrom && fresh.validUntil == old.validUntil)
        #expect(await revokedPassIds.contains(Demo.passId))
    }

    @Test("A pass revoked for another reason isn't replaced by agreeing")
    func lostCardIsNotReplaced() async throws {
        await server.revoke(passId: Demo.jamesPassId)

        _ = try await consent(["accessControl"], token: Demo.jamesToken)

        #expect(try await credential(token: Demo.jamesToken).status == 404)
    }

    @Test("Changing an optional purpose keeps the pass")
    func optionalChangeKeepsPass() async throws {
        _ = try await consent(["accessControl", "clubUpdates"])

        _ = try await consent(["accessControl"])

        #expect(await revokedPassIds.contains(Demo.passId) == false)
        #expect(try await credential().status == 200)
    }

    // MARK: - Export

    @Test("The export holds the member, consent history, passes and guests")
    func exportContents() async throws {
        _ = try await consent(["accessControl", "clubUpdates"])
        _ = try await consent(["accessControl"])
        _ = try await sponsor("Lerato Dube", on: "2026-10-12")

        let export = try await export()

        let member = try #require(export["member"] as? [String: Any])
        #expect(member["fullName"] as? String == "Thandi Mokoena")
        #expect(member["phone"] as? String == Demo.memberPhone)
        let consents = try #require(export["consents"] as? [[String: Any]])
        #expect(consents.map { $0["grantedPurposes"] as? [String] } == [["accessControl", "clubUpdates"], ["accessControl"]])
        let passes = try #require(export["passes"] as? [[String: Any]])
        #expect(passes.map { $0["id"] as? String } == [Demo.passId.uuidString])
        let guests = try #require(export["guests"] as? [[String: Any]])
        #expect(guests.first?["guestName"] as? String == "Lerato Dube")
        #expect(guests.first?["visitDate"] as? String == "2026-10-12")
    }

    @Test("The export lists gate scans of the member's own passes only")
    func exportScans() async throws {
        try await uploadScan(passId: Demo.passId)
        try await uploadScan(passId: Demo.jamesPassId)

        let scans = try #require(try await export()["gateScans"] as? [[String: Any]])

        #expect(scans.map { $0["passId"] as? String } == [Demo.passId.uuidString])
    }

    @Test("The export never includes another member's data")
    func exportIsPerMember() async throws {
        _ = try await sponsor("Lerato Dube", on: "2026-10-12")

        let export = try await export(token: Demo.jamesToken)

        #expect((export["guests"] as? [Any])?.isEmpty == true)
        #expect((export["member"] as? [String: Any])?["fullName"] as? String == "James van der Merwe")
    }

    // MARK: - Deletion

    @Test("A deleted member's session stops working and their phone can't sign in")
    func deletionEndsAccess() async throws {
        let response = try await server.send("DELETE", "/members/me", token: Demo.memberToken)

        #expect(response.status == 204)
        #expect(try await server.send("GET", "/members/me", token: Demo.memberToken).status == 401)
        #expect(try await server.signInMember().status == 401)
    }

    @Test("Deletion revokes passes, erases guests and consents, and keeps gate scans")
    func deletionErasesPersonalData() async throws {
        _ = try await consent(["accessControl"])
        _ = try await sponsor("Lerato Dube", on: "2026-10-12")
        let guestPassId = try #require(await server.sponsorships.first?.sponsorship.pass.id)
        try await uploadScan(passId: Demo.passId)

        _ = try await server.send("DELETE", "/members/me", token: Demo.memberToken)

        let revoked = await revokedPassIds
        #expect(revoked.contains(Demo.passId))
        #expect(revoked.contains(guestPassId))
        #expect(await server.sponsorships.isEmpty)
        #expect(await server.consents[Demo.memberId] == nil)
        #expect(await server.storedScanEvents.map(\.passId) == [Demo.passId])
    }

    @Test("Export and deletion are member endpoints", arguments: [("GET", "/members/me/export"), ("DELETE", "/members/me")])
    func memberOnly(method: String, path: String) async throws {
        #expect(try await server.send(method, path).status == 401)
        #expect(try await server.send(method, path, token: Demo.guardToken).status == 403)
    }
}
