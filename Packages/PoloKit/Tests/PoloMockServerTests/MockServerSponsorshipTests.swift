import CryptoKit
import Foundation
import PoloData
import PoloDomain
import PoloSecurity
import Testing
@testable import PoloMockServer

struct MockServerSponsorshipTests {
    /// 3 Oct 2026, 12:00 at the club.
    let server = MockServer(now: { Demo.now })
    let deviceKey = Curve25519.Signing.PrivateKey()

    func sponsor(_ name: String = "Lerato Dube", on day: String, token: String = Demo.memberToken) async throws -> MockResponse {
        let key = deviceKey.publicKey.rawRepresentation.base64EncodedString()
        return try await server.send(
            "POST", "/sponsorships", token: token,
            json: #"{"guestName":"\#(name)","visitDate":"\#(day)","devicePublicKey":"\#(key)"}"#
        )
    }

    func list(token: String = Demo.memberToken) async throws -> SponsorshipListDTO {
        let response = try await server.send(
            "GET", "/sponsorships", query: ["deviceKey": deviceKey.publicKey.rawRepresentation.hexString], token: token
        )
        #expect(response.status == 200)
        return try response.decoded(SponsorshipListDTO.self)
    }

    func scan(_ dto: SponsorshipDTO, at date: Date, revoked: Set<UUID> = []) throws -> AccessDecision {
        let credential = SignedCredential(payload: dto.credential.payload, signature: dto.credential.signature)
        let qr = try PassPresenter(deviceKey: deviceKey).qrPayload(for: credential, at: date)
        return PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey).verify(qr, at: date, revokedPassIds: revoked)
    }

    // MARK: - Create

    @Test("A guest pass is issued for the sponsor's device and is valid only on the visit's club day")
    func issuesDayBoundGuestPass() async throws {
        let response = try await sponsor(on: "2026-10-12")

        #expect(response.status == 201)
        let dto = try response.decoded(SponsorshipDTO.self)
        #expect(dto.guestName == "Lerato Dube")
        let visitDay = try Date("2026-10-12T00:00:00+02:00", strategy: .iso8601)
        guard case .allow(let pass) = try scan(dto, at: visitDay.addingTimeInterval(9 * 3_600)) else {
            Issue.record("Expected the guest pass to be allowed on the visit day")
            return
        }
        #expect(pass.kind == .guest(sponsorId: Demo.memberId))
        #expect(pass.memberId != Demo.memberId)
        #expect(pass.validFrom == visitDay)
        #expect(pass.validUntil == visitDay.addingTimeInterval(86_400))
        #expect(try scan(dto, at: visitDay.addingTimeInterval(-1)) == .deny(.notYetValid, pass: pass))
        #expect(try scan(dto, at: visitDay.addingTimeInterval(86_400)) == .deny(.expired, pass: pass))
    }

    @Test("The guest's name is trimmed")
    func trimsGuestName() async throws {
        let dto = try await sponsor("  Lerato Dube \\n", on: "2026-10-12").decoded(SponsorshipDTO.self)

        #expect(dto.guestName == "Lerato Dube")
    }

    @Test("An empty or overlong guest name is refused", arguments: ["   ", String(repeating: "a", count: 81)])
    func rejectsInvalidName(name: String) async throws {
        let response = try await sponsor(name, on: "2026-10-12")

        #expect(response.status == 422)
        #expect(response.errorCode == "invalid_guest_name")
    }

    @Test("A visit before today, past the booking horizon or not a real date is refused", arguments: [
        "2026-10-02", "2026-12-03", "2026-02-30", "12/10/2026",
    ])
    func rejectsInvalidVisitDate(day: String) async throws {
        let response = try await sponsor(on: day)

        #expect(response.status == 422)
        #expect(response.errorCode == "invalid_visit_date")
    }

    @Test("Today and the last day of the horizon can be booked", arguments: ["2026-10-03", "2026-12-02"])
    func acceptsBoundaryDays(day: String) async throws {
        #expect(try await sponsor(on: day).status == 201)
    }

    // MARK: - Monthly limit

    @Test("The fifth guest in a month is refused, while another month still has room")
    func enforcesMonthlyLimit() async throws {
        for day in ["2026-10-04", "2026-10-10", "2026-10-11", "2026-10-31"] {
            #expect(try await sponsor(on: day).status == 201)
        }

        let fifth = try await sponsor(on: "2026-10-20")
        let november = try await sponsor(on: "2026-11-01")

        #expect(fifth.status == 409)
        #expect(fifth.errorCode == "limit_reached")
        #expect(november.status == 201)
    }

    @Test("Each member has their own limit")
    func limitIsPerMember() async throws {
        for day in ["2026-10-04", "2026-10-10", "2026-10-11", "2026-10-31"] {
            _ = try await sponsor(on: day)
        }

        #expect(try await sponsor(on: "2026-10-20", token: Demo.jamesToken).status == 201)
    }

    // MARK: - List

    @Test("The list holds the member's own guests, soonest first, with credentials for the device in the query")
    func listsOwnGuests() async throws {
        _ = try await sponsor("Second", on: "2026-10-20")
        _ = try await sponsor("First", on: "2026-10-05")
        _ = try await sponsor("Someone else's", on: "2026-10-06", token: Demo.jamesToken)

        let list = try await list()

        #expect(list.monthlyLimit == 4)
        #expect(list.bookingHorizonDays == 60)
        #expect(list.sponsorships.map(\.guestName) == ["First", "Second"])
        let visitDay = try Date("2026-10-05T10:00:00+02:00", strategy: .iso8601)
        #expect(try scan(list.sponsorships[0], at: visitDay).isAllowed)
    }

    @Test("Listing without a valid device key is a bad request", arguments: [[:], ["deviceKey": "zz"], ["deviceKey": "0102"]])
    func listNeedsDeviceKey(query: [String: String]) async throws {
        let response = try await server.send("GET", "/sponsorships", query: query, token: Demo.memberToken)

        #expect(response.status == 400)
    }

    @Test("Sponsorship routes are for members only", arguments: [
        (nil as String?, 401), (Demo.guardToken, 403),
    ])
    func requiresMember(token: String?, status: Int) async throws {
        let response = try await server.send("POST", "/sponsorships", token: token, json: "{}")

        #expect(response.status == status)
    }

    // MARK: - Cancel

    @Test("Cancelling an upcoming guest revokes the pass and frees the slot")
    func cancelRevokesAndFreesSlot() async throws {
        var ids: [UUID] = []
        for day in ["2026-10-04", "2026-10-10", "2026-10-11", "2026-10-31"] {
            ids.append(try await sponsor(on: day).decoded(SponsorshipDTO.self).id)
        }
        let cancelled = try await list().sponsorships[1]

        let response = try await server.send("DELETE", "/sponsorships/\(ids[1].uuidString)", token: Demo.memberToken)

        #expect(response.status == 204)
        #expect(try await list().sponsorships.map(\.id) == [ids[0], ids[2], ids[3]])
        let revocations = try await server.send("GET", "/revocations", token: Demo.guardToken).decoded(RevocationListDTO.self)
        let visitDay = try Date("2026-10-10T10:00:00+02:00", strategy: .iso8601)
        guard case .deny(.revoked, _) = try scan(cancelled, at: visitDay, revoked: Set(revocations.passIds)) else {
            Issue.record("Expected the cancelled guest pass to be denied as revoked")
            return
        }
        #expect(try await sponsor(on: "2026-10-20").status == 201)
    }

    @Test("A guest pass can't be cancelled once its day has started")
    func cannotCancelOnVisitDay() async throws {
        let id = try await sponsor(on: "2026-10-03").decoded(SponsorshipDTO.self).id

        let response = try await server.send("DELETE", "/sponsorships/\(id.uuidString)", token: Demo.memberToken)

        #expect(response.status == 409)
        #expect(response.errorCode == "visit_started")
    }

    @Test("Another member's guest, a cancelled one or an unknown id isn't found")
    func cancelUnknownIsNotFound() async throws {
        let id = try await sponsor(on: "2026-10-12").decoded(SponsorshipDTO.self).id
        let path = "/sponsorships/\(id.uuidString)"

        let byJames = try await server.send("DELETE", path, token: Demo.jamesToken)
        _ = try await server.send("DELETE", path, token: Demo.memberToken)
        let again = try await server.send("DELETE", path, token: Demo.memberToken)
        let unknown = try await server.send("DELETE", "/sponsorships/not-an-id", token: Demo.memberToken)

        #expect(byJames.status == 404)
        #expect(again.status == 404)
        #expect(unknown.status == 404)
    }
}

private extension AccessDecision {
    var isAllowed: Bool {
        if case .allow = self { return true }
        return false
    }
}
