import Foundation
import PoloData
import PoloMockServer
import Testing

/// `HTTPAPIClient` + `AuthSession` against a stub that accepts only the fresh access token.
struct TokenRefreshTests {
    private static let member = MockResponse(status: 200, json: WireJSON.member)
    private static let rejected = MockResponse.error(status: 401, code: "unauthorized", message: "")

    /// Answers `/members/me` for the fresh token only (anything else gets `fallback`),
    /// and `/auth/refresh` with `refresh`.
    private static func server(
        fallback: MockResponse = rejected,
        refresh: @escaping @Sendable () throws -> MockResponse = { MockResponse(status: 200, json: AuthTokens.fresh.json) }
    ) -> @Sendable (MockRequest) async throws -> MockResponse {
        { request in
            if request.path == "/auth/refresh" { return try refresh() }
            return request.header("Authorization") == "Bearer access-2" ? member : fallback
        }
    }

    @Test("A rejected token is refreshed once and the request retried with the new one")
    func refreshesAndRetries() async throws {
        let stub = StubbedClient(respond: Self.server())

        let member = try await stub.client.send(PoloAPI.me)

        #expect(member.fullName == "Thandi Mokoena")
        let requests = await stub.recorder.requests
        #expect(requests.map(\.path) == ["/members/me", "/auth/refresh", "/members/me"])
        #expect(requests.map { $0.header("Authorization") } == ["Bearer access-1", nil, "Bearer access-2"])
        let refreshBody = try #require(requests[1].body)
        #expect(String(decoding: refreshBody, as: UTF8.self) == #"{"refreshToken":"refresh-1"}"#)
        #expect(await stub.auth.tokens == .fresh)
    }

    @Test("Concurrent requests rejected together trigger exactly one refresh")
    func concurrentRejectionsShareOneRefresh() async throws {
        let parallel = 5
        let barrier = Barrier(count: parallel)
        let stub = StubbedClient { request in
            if request.path == "/auth/refresh" { return MockResponse(status: 200, json: AuthTokens.fresh.json) }
            guard request.header("Authorization") == "Bearer access-2" else {
                // Hold every stale request until all of them are in flight, then reject them together.
                await barrier.arrive()
                return Self.rejected
            }
            return Self.member
        }

        let members = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<parallel {
                group.addTask { try await stub.client.send(PoloAPI.me).fullName }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }

        // Holds under any interleaving: a late 401 sees the token already replaced and retries without refreshing.
        #expect(members.count == parallel)
        #expect(await stub.requests(to: "/auth/refresh").count == 1)
        let retries = await stub.requests(to: "/members/me").filter { $0.header("Authorization") == "Bearer access-2" }
        #expect(retries.count == parallel)
    }

    @Test("A rejected refresh token ends the session")
    func rejectedRefreshEndsSession() async {
        let stub = StubbedClient(respond: Self.server { Self.rejected })

        await #expect(throws: APIError.unauthorized) {
            try await stub.client.send(PoloAPI.me)
        }
        #expect(await stub.auth.tokens == nil)
    }

    @Test("An offline refresh keeps the session for a later retry")
    func offlineRefreshKeepsSession() async {
        let stub = StubbedClient(respond: Self.server { throw URLError(.notConnectedToInternet) })

        await #expect(throws: APIError.offline) {
            try await stub.client.send(PoloAPI.me)
        }
        #expect(await stub.auth.tokens == .stale)
    }

    @Test("A retry rejected again surfaces unauthorized without another refresh")
    func retriesOnlyOnce() async {
        let stub = StubbedClient { request in
            request.path == "/auth/refresh" ? MockResponse(status: 200, json: AuthTokens.fresh.json) : Self.rejected
        }

        await #expect(throws: APIError.unauthorized) {
            try await stub.client.send(PoloAPI.me)
        }
        #expect(await stub.requests(to: "/auth/refresh").count == 1)
        #expect(await stub.requests(to: "/members/me").count == 2)
    }

    @Test("A forbidden response doesn't trigger a refresh")
    func forbiddenDoesNotRefresh() async {
        let stub = StubbedClient(respond: Self.server(fallback: .error(status: 403, code: "forbidden", message: "")))

        await #expect(throws: APIError.server(status: 403, code: "forbidden")) {
            try await stub.client.send(PoloAPI.me)
        }
        #expect(await stub.requests(to: "/auth/refresh").isEmpty)
        #expect(await stub.auth.tokens == .stale)
    }
}
