import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import Testing

struct ConsentRepositoryTests {
    static let recordJSON = #"{"version":3,"grantedPurposes":["accessControl","clubUpdates"],"recordedAt":"2026-10-03T10:00:00Z"}"#

    @Test("The policy is read from wire JSON")
    func decodesPolicy() async throws {
        let stub = StubbedClient(tokens: nil) { _ in
            MockResponse(status: 200, json: #"""
            {"version":3,"items":[
              {"purpose":"accessControl","title":"Club access","summary":"Pass and gate log.","required":true},
              {"purpose":"clubUpdates","title":"Updates","summary":"Club news.","required":false}
            ]}
            """#)
        }

        let policy = try await ConsentRepository(api: stub.client).policy()

        #expect(policy == ConsentPolicy(version: 3, items: [
            .init(purpose: .accessControl, title: "Club access", summary: "Pass and gate log.", isRequired: true),
            .init(purpose: .clubUpdates, title: "Updates", summary: "Club news.", isRequired: false),
        ]))
        #expect(await stub.request?.path == "/consent/policy")
    }

    @Test("A policy with a purpose this app doesn't know can't be decoded")
    func rejectsUnknownPurpose() async {
        let stub = StubbedClient(tokens: nil) { _ in
            MockResponse(status: 200, json: #"{"version":3,"items":[{"purpose":"dna","title":"","summary":"","required":true}]}"#)
        }

        await #expect(throws: APIError.decoding) {
            try await ConsentRepository(api: stub.client).policy()
        }
    }

    @Test("The member's record is read from wire JSON")
    func decodesRecord() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: Self.recordJSON) }

        let record = try await ConsentRepository(api: stub.client).record()

        #expect(record == ConsentRecord(
            version: 3,
            grantedPurposes: [.accessControl, .clubUpdates],
            recordedAt: ISO8601DateFormatter().date(from: "2026-10-03T10:00:00Z")!
        ))
    }

    @Test("A record keeps the purposes this app knows, so an older version's record still reads")
    func recordDropsUnknownPurposes() async throws {
        let stub = StubbedClient { _ in
            MockResponse(status: 200, json: #"{"version":1,"grantedPurposes":["accessControl","photo"],"recordedAt":"2026-10-03T10:00:00Z"}"#)
        }

        let record = try await ConsentRepository(api: stub.client).record()

        #expect(record?.grantedPurposes == [.accessControl])
    }

    @Test("A 404 means the member hasn't agreed to anything yet")
    func notFoundMeansNoRecord() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 404, json: #"{"error":{"code":"consent_not_found","message":""}}"#) }

        let record = try await ConsentRepository(api: stub.client).record()

        #expect(record == nil)
    }

    @Test("Accepting sends the version and the granted purposes with PUT")
    func acceptSendsChoice() async throws {
        let stub = StubbedClient { _ in MockResponse(status: 200, json: Self.recordJSON) }

        _ = try await ConsentRepository(api: stub.client).accept([.clubUpdates, .accessControl], version: 3)

        let request = try #require(await stub.request)
        #expect(request.method == "PUT")
        #expect(request.path == "/members/me/consent")
        let body = try #require(request.body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["version"] as? Int == 3)
        #expect(json["grantedPurposes"] as? [String] == ["accessControl", "clubUpdates"])
    }

    @Test("Accepting an outdated version surfaces the conflict")
    func acceptConflict() async {
        let stub = StubbedClient { _ in MockResponse(status: 409, json: #"{"error":{"code":"consent_version_outdated","message":""}}"#) }

        await #expect(throws: APIError.conflict) {
            try await ConsentRepository(api: stub.client).accept([.accessControl], version: 1)
        }
    }
}
