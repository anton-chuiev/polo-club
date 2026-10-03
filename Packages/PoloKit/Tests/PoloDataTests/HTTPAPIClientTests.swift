import CryptoKit
import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import Testing

struct HTTPAPIClientTests {
    // MARK: - Request building

    @Test("A query endpoint sends its method, path and query items")
    func buildsQueryRequest() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: #"{"passIds":[],"cursor":7}"#) }

        _ = try await stub.client.send(PoloAPI.revocations(since: 7))

        let request = try #require(await stub.request)
        #expect(request.method == "GET")
        #expect(request.path == "/revocations")
        #expect(request.query == ["since": "7"])
    }

    @Test("A body endpoint sends JSON with a matching content type")
    func buildsJSONBody() async throws {
        let stub = StubbedClient { _ in
            MockResponse(
                status: 200,
                json: #"{"accessToken":"a","refreshToken":"r","memberId":"6F1C2D3E-0001-4A5B-9C8D-000000000001"}"#
            )
        }

        _ = try await stub.client.send(PoloAPI.verifyOTP(phone: "+27820000001", code: "123456"))

        let request = try #require(await stub.request)
        #expect(request.method == "POST")
        #expect(request.header("Content-Type") == "application/json")
        let body = try #require(request.body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(json == ["phone": "+27820000001", "code": "123456"])
    }

    @Test("Authenticated endpoints carry the bearer token")
    func addsBearerToken() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: WireJSON.member) }

        _ = try await stub.client.send(PoloAPI.me)

        #expect(await stub.request?.header("Authorization") == "Bearer access-1")
    }

    @Test("Public endpoints never send the token")
    func omitsTokenOnPublicEndpoints() async throws {
        let stub = StubbedClient { _ in .noContent }

        try await stub.client.send(PoloAPI.requestOTP(phone: "+27820000001"))

        #expect(await stub.request?.header("Authorization") == nil)
    }

    @Test("Without a session an authenticated call fails locally and sends nothing")
    func failsLocallyWithoutToken() async throws {
        let stub = StubbedClient(tokens: nil) { _ in MockResponse(status: 200, json: WireJSON.member) }

        await #expect(throws: APIError.unauthorized) {
            try await stub.client.send(PoloAPI.me)
        }
        #expect(await stub.recorder.requests.isEmpty)
    }

    @Test("Scan events go out with a flattened decision and deny reason")
    func encodesScanEvents() async throws {
        let allowed = ScanEvent(id: UUID(), passId: UUID(), gateId: "main-gate", scannedAt: .now, decision: .allowed)
        let denied = ScanEvent(id: UUID(), passId: nil, gateId: "main-gate", scannedAt: .now, decision: .denied(.staleCode))
        let stub = StubbedClient { _ in MockResponse(status: 200, json: #"{"accepted":[],"duplicates":[]}"#) }

        _ = try await stub.client.send(PoloAPI.uploadScanEvents([allowed, denied]))

        let body = try #require(await stub.request?.body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: [[String: Any]]])
        let events = try #require(json["events"])
        #expect(events[0]["decision"] as? String == "allowed")
        #expect(events[0]["denyReason"] == nil)
        #expect(events[1]["decision"] as? String == "denied")
        #expect(events[1]["denyReason"] as? String == "staleCode")
    }

    // MARK: - Decoding

    @Test("A member body becomes a domain Member")
    func decodesMember() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: WireJSON.member) }

        let member = try await stub.client.send(PoloAPI.me)

        #expect(member == Member(
            id: UUID(uuidString: "6F1C2D3E-0001-4A5B-9C8D-000000000001")!,
            fullName: "Thandi Mokoena",
            tier: .full,
            photoURL: URL(string: "https://cdn.poloclub.test/p/1.jpg"),
            vehicles: [Vehicle(plate: "CA 123-456")]
        ))
    }

    @Test("A revocation body becomes a set of pass ids with its cursor")
    func decodesRevocations() async throws {
        let id = UUID()
        let stub = StubbedClient { _ in
            MockResponse(status: 200, json: #"{"passIds":["\#(id.uuidString)","\#(id.uuidString)"],"cursor":3}"#)
        }

        let list = try await stub.client.send(PoloAPI.revocations(since: 0))

        #expect(list == RevocationList(passIds: [id], cursor: 3))
    }

    @Test("Credential bytes arrive base64-encoded and are kept verbatim")
    func decodesCredential() async throws {
        let payload = Data("claims".utf8)
        let signature = Data([0x01, 0x02, 0xFF])
        let stub = StubbedClient { _ in
            MockResponse(
                status: 200,
                json: #"{"payload":"\#(payload.base64EncodedString())","signature":"\#(signature.base64EncodedString())"}"#
            )
        }

        let credential = try await stub.client.send(PoloAPI.credential(devicePublicKey: Curve25519.Signing.PrivateKey().publicKey))

        #expect(credential.payload == payload)
        #expect(credential.signature == signature)
    }

    @Test("A body that doesn't match the wire shape is a decoding error")
    func rejectsMalformedBody() async {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: #"{"unexpected":true}"#) }

        await #expect(throws: APIError.decoding) {
            try await stub.client.send(PoloAPI.me)
        }
    }

    @Test("A value the domain can't represent is a decoding error")
    func rejectsUnknownTier() async {
        let json = WireJSON.member.replacingOccurrences(of: #""full""#, with: #""platinum""#)
        let stub = StubbedClient { _ in MockResponse(status: 200, json: json) }

        await #expect(throws: APIError.decoding) {
            try await stub.client.send(PoloAPI.me)
        }
    }

    // MARK: - Errors

    @Test(
        "Non-2xx responses map to typed errors",
        arguments: [
            (MockResponse.error(status: 401, code: "unauthorized", message: ""), APIError.unauthorized),
            (MockResponse.error(status: 404, code: "not_found", message: ""), .notFound),
            (MockResponse.error(status: 409, code: "conflict", message: ""), .conflict),
            (MockResponse.error(status: 500, code: "boom", message: ""), .server(status: 500, code: "boom")),
            (MockResponse(status: 503), .server(status: 503, code: nil)),
        ]
    )
    func mapsStatusCodes(response: MockResponse, expected: APIError) async {
        let stub = StubbedClient { _ in response }

        // A public endpoint, so a 401 maps directly instead of going through token refresh.
        await #expect(throws: expected) {
            try await stub.client.send(PoloAPI.guardSession(gateId: "main-gate", pin: "4321"))
        }
    }

    @Test(
        "Transport failures map to offline, cancelled or transport",
        arguments: [
            (URLError.Code.notConnectedToInternet, APIError.offline),
            (.networkConnectionLost, .offline),
            (.cancelled, .cancelled),
            (.timedOut, .transport(.timedOut)),
        ]
    )
    func mapsTransportErrors(code: URLError.Code, expected: APIError) async {
        let stub = StubbedClient { _ in throw URLError(code) }

        await #expect(throws: expected) {
            try await stub.client.send(PoloAPI.me)
        }
    }
}

enum WireJSON {
    static let member = """
    {
      "id": "6F1C2D3E-0001-4A5B-9C8D-000000000001",
      "fullName": "Thandi Mokoena",
      "tier": "full",
      "photoUrl": "https://cdn.poloclub.test/p/1.jpg",
      "vehicles": [{ "plate": "CA 123-456" }]
    }
    """
}
