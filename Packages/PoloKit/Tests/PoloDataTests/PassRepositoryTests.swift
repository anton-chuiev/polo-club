import CryptoKit
import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import PoloSecurity
import Testing

struct PassRepositoryTests {
    static let issuerKey = Curve25519.Signing.PrivateKey()
    static let passId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000001")!
    static let memberId = UUID(uuidString: "6F1C2D3E-0001-4A5B-9C8D-000000000001")!
    static let memberJSON = #"""
    {"id":"6F1C2D3E-0001-4A5B-9C8D-000000000001","fullName":"Thandi Mokoena","tier":"full","photoUrl":null,"vehicles":[]}
    """#
    static let notFoundJSON = #"{"error":{"code":"pass_not_found","message":""}}"#

    let deviceKeys = InMemoryValueStore<Data>()
    let cache = InMemoryValueStore<PassRepository.CacheEntry>()
    let fence = SessionFence()

    func makeRepository(_ client: StubbedClient, issuer: Curve25519.Signing.PrivateKey = Self.issuerKey) -> PassRepository {
        PassRepository(api: client.client, deviceKey: DeviceKey(store: deviceKeys), cache: cache, fence: fence, issuerPublicKey: issuer.publicKey)
    }

    /// Answers like the club server: issues a credential for the device key in the request body.
    static func server(credential: MockResponse? = nil) -> StubbedClient {
        StubbedClient { request in
            switch request.path {
            case "/passes/credential":
                if let credential { return credential }
                return try issue(for: request)
            case "/members/me":
                return MockResponse(status: 200, json: memberJSON)
            default:
                return MockResponse(status: 500, json: "{}")
            }
        }
    }

    static func issue(for request: MockRequest, signer: Curve25519.Signing.PrivateKey = issuerKey) throws -> MockResponse {
        let body = try #require(request.body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
        let rawKey = try #require(json["devicePublicKey"].flatMap { Data(base64Encoded: $0) })
        let pass = Pass(
            id: passId, memberId: memberId, kind: .member,
            validFrom: Date(timeIntervalSince1970: 1_767_225_600), validUntil: Date(timeIntervalSince1970: 1_830_297_599)
        )
        let credential = try PassIssuer(signingKey: signer)
            .issue(pass: pass, devicePublicKey: Curve25519.Signing.PublicKey(rawRepresentation: rawKey))
        return MockResponse(status: 200, json: #"""
        {"payload":"\#(credential.payload.base64EncodedString())","signature":"\#(credential.signature.base64EncodedString())"}
        """#)
    }

    // MARK: - Refresh

    @Test("A refresh returns the pass and the member, and caches them for offline")
    func refreshCaches() async throws {
        let repository = makeRepository(Self.server())

        let fetched = try #require(try await repository.refresh())

        #expect(fetched.pass.id == Self.passId)
        #expect(fetched.member.fullName == "Thandi Mokoena")
        #expect(repository.cachedPass() == fetched)
    }

    @Test("The first refresh creates a device key and later ones reuse it")
    func deviceKeyIsCreatedOnce() async throws {
        let client = Self.server()
        let repository = makeRepository(client)

        _ = try await repository.refresh()
        let firstKey = try #require(deviceKeys.value)
        _ = try await repository.refresh()

        #expect(deviceKeys.value == firstKey)
        let bodies = await client.requests(to: "/passes/credential").compactMap(\.body)
        #expect(bodies.count == 2)
        #expect(Set(bodies).count == 1)
    }

    @Test("The credential is bound to the stored key, so the presenter's QR is accepted by a guard")
    func presenterMatchesCredential() async throws {
        let repository = makeRepository(Self.server())
        let fetched = try #require(try await repository.refresh())
        let now = Date(timeIntervalSince1970: 1_800_000_015)

        let qr = try repository.presenter().qrPayload(for: fetched.credential, at: now)

        let decision = PassVerifier(issuerPublicKey: Self.issuerKey.publicKey).verify(qr, at: now, revokedPassIds: [])
        #expect(decision == .allow(fetched.pass))
    }

    @Test("Offline, the refresh fails and the cached pass stays")
    func offlineKeepsCache() async throws {
        let repository = makeRepository(Self.server())
        let cached = try await repository.refresh()
        let offline = makeRepository(StubbedClient { _ in throw URLError(.notConnectedToInternet) })

        await #expect(throws: PassError.api(.offline)) {
            try await offline.refresh()
        }
        #expect(offline.cachedPass() == cached)
    }

    @Test("No active pass clears the cache, so a revoked QR isn't shown")
    func notFoundClearsCache() async throws {
        _ = try await makeRepository(Self.server()).refresh()
        let repository = makeRepository(Self.server(credential: MockResponse(status: 404, json: Self.notFoundJSON)))

        let fetched = try await repository.refresh()

        #expect(fetched == nil)
        #expect(repository.cachedPass() == nil)
    }

    @Test("A 404 for the member, not the pass, keeps the cached pass")
    func memberNotFoundKeepsCache() async throws {
        let cached = try await makeRepository(Self.server()).refresh()
        let client = StubbedClient { request in
            request.path == "/members/me"
                ? MockResponse(status: 404, json: #"{"error":{"code":"not_found","message":""}}"#)
                : try Self.issue(for: request)
        }
        let repository = makeRepository(client)

        await #expect(throws: PassError.api(.notFound)) {
            try await repository.refresh()
        }
        #expect(repository.cachedPass() == cached)
    }

    @Test("A credential not signed by the club is rejected and not cached")
    func rejectsForeignCredential() async throws {
        let forger = Curve25519.Signing.PrivateKey()
        let client = StubbedClient { request in
            request.path == "/members/me"
                ? MockResponse(status: 200, json: Self.memberJSON)
                : try Self.issue(for: request, signer: forger)
        }
        let repository = makeRepository(client)

        await #expect(throws: PassError.invalidCredential) {
            try await repository.refresh()
        }
        #expect(cache.value == nil)
    }

    @Test("A Keychain that can't store the device key fails before any request")
    func keychainFailure() async throws {
        let client = Self.server()
        let repository = PassRepository(
            api: client.client,
            deviceKey: DeviceKey(store: InMemoryValueStore<Data>(failingWith: .unexpectedStatus(-25_300))),
            cache: cache,
            fence: fence,
            issuerPublicKey: Self.issuerKey.publicKey
        )

        await #expect(throws: PassError.deviceKeyUnavailable) {
            try await repository.refresh()
        }
        #expect(await client.request == nil)
    }

    // MARK: - Cache and sign-out

    @Test("A cached credential that no longer verifies isn't shown")
    func tamperedCacheIsIgnored() async throws {
        _ = try await makeRepository(Self.server()).refresh()

        let otherIssuer = makeRepository(Self.server(), issuer: Curve25519.Signing.PrivateKey())

        #expect(otherIssuer.cachedPass() == nil)
    }

    @Test("Without a device key there is no presenter — a new key wouldn't match the credential")
    func presenterNeedsExistingKey() {
        let repository = makeRepository(Self.server())

        #expect(throws: PassError.deviceKeyUnavailable) {
            try repository.presenter()
        }
        #expect(deviceKeys.value == nil)
    }

    @Test("Clearing forgets the pass and the device key")
    func clearRemovesEverything() async throws {
        let repository = makeRepository(Self.server())
        _ = try await repository.refresh()

        repository.clear()

        #expect(repository.cachedPass() == nil)
        #expect(deviceKeys.value == nil)
    }

    @Test("A refresh still in flight at sign-out doesn't write the member's pass back")
    func signOutDuringRefresh() async throws {
        let started = Gate()
        let release = Gate()
        let repository = makeRepository(StubbedClient { request in
            guard request.path == "/members/me" else { return try Self.issue(for: request) }
            await started.open()
            await release.wait()
            return MockResponse(status: 200, json: Self.memberJSON)
        })
        let refresh = Task { try await repository.refresh() }
        await started.wait()

        fence.endSession()
        repository.clear()
        await release.open()
        _ = try await refresh.value

        #expect(cache.value == nil)
    }
}
