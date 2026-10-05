import CryptoKit
import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import PoloSecurity
import Testing

struct SponsorshipRepositoryTests {
    static let issuerKey = Curve25519.Signing.PrivateKey()
    static let sponsorId = UUID(uuidString: "6F1C2D3E-0001-4A5B-9C8D-000000000001")!
    static let firstId = UUID(uuidString: "5B000000-0000-4000-8000-000000000001")!
    static let secondId = UUID(uuidString: "5B000000-0000-4000-8000-000000000002")!

    let deviceKeys = InMemoryValueStore<Data>()
    let cache = InMemoryValueStore<SponsorshipRepository.CacheEntry>()
    let fence = SessionFence()

    func makeRepository(_ client: StubbedClient, issuer: Curve25519.Signing.PrivateKey = Self.issuerKey) -> SponsorshipRepository {
        SponsorshipRepository(
            api: client.client, deviceKey: DeviceKey(store: deviceKeys), cache: cache, fence: fence,
            issuerPublicKey: issuer.publicKey
        )
    }

    // MARK: - Wire stubs

    /// Two guests, the later visit first, with credentials for the device key in the query.
    static func listServer(signer: Curve25519.Signing.PrivateKey = issuerKey, kind: PassKind = .guest(sponsorId: sponsorId)) -> StubbedClient {
        StubbedClient { request in
            guard request.method == "GET", request.path == "/sponsorships" else { return MockResponse(status: 500, json: "{}") }
            return try list(for: request, signer: signer, kind: kind)
        }
    }

    static func list(
        for request: MockRequest, signer: Curve25519.Signing.PrivateKey = issuerKey, kind: PassKind = .guest(sponsorId: sponsorId)
    ) throws -> MockResponse {
        let key = try deviceKey(hex: request.query["deviceKey"])
        return MockResponse(status: 200, json: #"""
        {"monthlyLimit":4,"bookingHorizonDays":60,"sponsorships":[
          \#(try guestJSON(id: secondId, name: "Sipho Nkosi", day: "2026-10-20", key: key, signer: signer, kind: kind)),
          \#(try guestJSON(id: firstId, name: "Lerato Dube", day: "2026-10-12", key: key, signer: signer, kind: kind))
        ]}
        """#)
    }

    static func guestJSON(
        id: UUID, name: String, day: String, key: Curve25519.Signing.PublicKey,
        signer: Curve25519.Signing.PrivateKey = issuerKey, kind: PassKind = .guest(sponsorId: sponsorId)
    ) throws -> String {
        let start = try Date("\(day)T00:00:00+02:00", strategy: .iso8601)
        let pass = Pass(id: UUID(), memberId: UUID(), kind: kind, validFrom: start, validUntil: start.addingTimeInterval(86_400))
        let credential = try PassIssuer(signingKey: signer).issue(pass: pass, devicePublicKey: key)
        return #"""
        {"id":"\#(id.uuidString)","guestName":"\#(name)","credential":{"payload":"\#(credential.payload.base64EncodedString())","signature":"\#(credential.signature.base64EncodedString())"}}
        """#
    }

    static func deviceKey(hex: String?) throws -> Curve25519.Signing.PublicKey {
        let raw = try #require(hex.flatMap { Data(hexString: $0) })
        return try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    static func deviceKey(body: Data?) throws -> Curve25519.Signing.PublicKey {
        let body = try #require(body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
        let raw = try #require(json["devicePublicKey"].flatMap { Data(base64Encoded: $0) })
        return try Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    static func error(_ status: Int, code: String) -> MockResponse {
        MockResponse(status: status, json: #"{"error":{"code":"\#(code)","message":""}}"#)
    }

    /// Answers the list like `listServer`, and the given mutation for POST / DELETE.
    static func server(mutation: @escaping @Sendable (MockRequest) throws -> MockResponse) -> StubbedClient {
        StubbedClient { request in
            request.method == "GET" ? try list(for: request) : try mutation(request)
        }
    }

    // MARK: - Refresh

    @Test("A refresh returns the policy and the guests soonest first, and caches them for offline")
    func refreshCaches() async throws {
        let repository = makeRepository(Self.listServer())

        let list = try await repository.refresh()

        #expect(list.policy == SponsorshipPolicy(monthlyLimit: 4, bookingHorizonDays: 60))
        #expect(list.guests.map(\.sponsorship.guestName) == ["Lerato Dube", "Sipho Nkosi"])
        #expect(list.guests.map(\.id) == [Self.firstId, Self.secondId])
        #expect(repository.cachedGuests() == list)
    }

    @Test("Guest credentials are bound to this device's key, so the presenter's QR is allowed on the visit day")
    func presenterMatchesGuestCredential() async throws {
        let repository = makeRepository(Self.listServer())
        let guest = try #require(try await repository.refresh().guests.first)
        let visit = guest.sponsorship.visitDate.addingTimeInterval(10 * 3_600)

        let qr = try repository.presenter().qrPayload(for: guest.credential, at: visit)

        let decision = PassVerifier(issuerPublicKey: Self.issuerKey.publicKey).verify(qr, at: visit, revokedPassIds: [])
        #expect(decision == .allow(guest.sponsorship.pass))
    }

    @Test("The member's pass and the guest passes share one device key")
    func sharesDeviceKeyWithPass() async throws {
        let deviceKey = DeviceKey(store: deviceKeys)
        let guestsClient = Self.listServer()
        let passClient = PassRepositoryTests.server()
        let guests = SponsorshipRepository(
            api: guestsClient.client, deviceKey: deviceKey, cache: cache, fence: fence, issuerPublicKey: Self.issuerKey.publicKey
        )
        let pass = PassRepository(
            api: passClient.client, deviceKey: deviceKey, cache: InMemoryValueStore(), fence: fence,
            issuerPublicKey: PassRepositoryTests.issuerKey.publicKey
        )

        // Both first refreshes at once: each finds no key, but only one may be created.
        async let guestList = guests.refresh()
        async let memberPass = pass.refresh()
        _ = try await (guestList, memberPass)

        let guestKey = try await #require(guestsClient.request?.query["deviceKey"])
        let passKey = try Self.deviceKey(body: await passClient.requests(to: "/passes/credential").first?.body)
        #expect(guestKey == passKey.rawRepresentation.hexString)
        let stored = try Curve25519.Signing.PrivateKey(rawRepresentation: try #require(deviceKeys.value))
        #expect(stored.publicKey.rawRepresentation == passKey.rawRepresentation)
    }

    @Test("Offline, the refresh fails and the cached guests stay")
    func offlineKeepsCache() async throws {
        let cached = try await makeRepository(Self.listServer()).refresh()
        let offline = makeRepository(StubbedClient { _ in throw URLError(.notConnectedToInternet) })

        await #expect(throws: SponsorshipError.api(.offline)) {
            try await offline.refresh()
        }
        #expect(offline.cachedGuests() == cached)
    }

    @Test("A credential not signed by the club, or not a guest pass, is rejected and not cached", arguments: [
        (Curve25519.Signing.PrivateKey(), PassKind.guest(sponsorId: sponsorId)),
        (issuerKey, .member),
    ])
    func rejectsInvalidCredential(signer: Curve25519.Signing.PrivateKey, kind: PassKind) async throws {
        let repository = makeRepository(Self.listServer(signer: signer, kind: kind))

        await #expect(throws: SponsorshipError.invalidCredential) {
            try await repository.refresh()
        }
        #expect(cache.value == nil)
    }

    @Test("A cached guest whose credential no longer verifies isn't shown")
    func tamperedCacheIsIgnored() async throws {
        _ = try await makeRepository(Self.listServer()).refresh()

        let otherIssuer = makeRepository(Self.listServer(), issuer: Curve25519.Signing.PrivateKey())

        #expect(otherIssuer.cachedGuests()?.guests.isEmpty == true)
    }

    // MARK: - Sponsor

    @Test("Sponsoring sends the name and the visit's club day, and adds the guest to the cached list")
    func sponsorAddsGuest() async throws {
        let newId = UUID()
        let client = Self.server { request in
            try MockResponse(status: 201, json: Self.guestJSON(
                id: newId, name: "Ayanda Zulu", day: "2026-10-15", key: Self.deviceKey(body: request.body)
            ))
        }
        let repository = makeRepository(client)
        _ = try await repository.refresh()
        // 23:30 UTC on 14 Oct is already 15 Oct at the club.
        let picked = try Date("2026-10-14T23:30:00Z", strategy: .iso8601)

        let list = try await repository.sponsor(guestName: "Ayanda Zulu", visitDate: picked)

        let body = try #require(await client.requests(to: "/sponsorships").last?.body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(json["guestName"] == "Ayanda Zulu")
        #expect(json["visitDate"] == "2026-10-15")
        #expect(list.guests.map(\.id) == [Self.firstId, newId, Self.secondId])
        #expect(repository.cachedGuests() == list)
    }

    @Test("Without a cached list, sponsoring fetches the whole list")
    func sponsorWithoutCacheFetches() async throws {
        let client = Self.server { request in
            try MockResponse(status: 201, json: Self.guestJSON(
                id: Self.firstId, name: "Lerato Dube", day: "2026-10-12", key: Self.deviceKey(body: request.body)
            ))
        }
        let repository = makeRepository(client)

        let list = try await repository.sponsor(guestName: "Lerato Dube", visitDate: Date())

        #expect(list.guests.count == 2)
        #expect(await client.requests(to: "/sponsorships").map(\.method) == ["POST", "GET"])
    }

    @Test("The server's refusals become typed errors and leave the cache as it was", arguments: [
        (409, "limit_reached", SponsorshipError.limitReached),
        (422, "invalid_visit_date", .invalidVisitDate),
        (422, "invalid_guest_name", .invalidGuestName),
        (422, "something_else", .api(.server(status: 422, code: "something_else"))),
    ])
    func sponsorRefusals(status: Int, code: String, expected: SponsorshipError) async throws {
        let repository = makeRepository(Self.server { _ in Self.error(status, code: code) })
        let cached = try await repository.refresh()

        await #expect(throws: expected) {
            try await repository.sponsor(guestName: "Lerato Dube", visitDate: Date())
        }
        #expect(repository.cachedGuests() == cached)
    }

    // MARK: - Cancel

    @Test("Cancelling removes the guest from the cached list", arguments: [204, 404])
    func cancelRemovesGuest(status: Int) async throws {
        let client = Self.server { _ in status == 204 ? .noContent : Self.error(404, code: "sponsorship_not_found") }
        let repository = makeRepository(client)
        _ = try await repository.refresh()

        let list = try await repository.cancel(Self.firstId)

        #expect(await client.requests(to: "/sponsorships/\(Self.firstId.uuidString)").first?.method == "DELETE")
        #expect(list.guests.map(\.id) == [Self.secondId])
        #expect(repository.cachedGuests() == list)
    }

    @Test("A visit that has started can't be cancelled, and the guest stays")
    func cancelTooLate() async throws {
        let repository = makeRepository(Self.server { _ in Self.error(409, code: "visit_started") })
        let cached = try await repository.refresh()

        await #expect(throws: SponsorshipError.tooLateToCancel) {
            try await repository.cancel(Self.firstId)
        }
        #expect(repository.cachedGuests() == cached)
    }

    // MARK: - Sign-out

    @Test("A refresh still in flight at sign-out doesn't write the guests back")
    func signOutDuringRefresh() async throws {
        let started = Gate()
        let release = Gate()
        let repository = makeRepository(StubbedClient { request in
            await started.open()
            await release.wait()
            return try Self.list(for: request)
        })
        let refresh = Task { try await repository.refresh() }
        await started.wait()

        fence.endSession()
        repository.clear()
        await release.open()
        _ = try await refresh.value

        #expect(cache.value == nil)
    }

    @Test("Clearing forgets the guests but leaves the device key to the pass repository")
    func clearKeepsDeviceKey() async throws {
        let repository = makeRepository(Self.listServer())
        _ = try await repository.refresh()

        repository.clear()

        #expect(repository.cachedGuests() == nil)
        #expect(deviceKeys.value != nil)
    }
}
