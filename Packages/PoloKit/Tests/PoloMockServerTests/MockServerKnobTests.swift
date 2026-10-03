import Foundation
import Testing
@testable import PoloMockServer

struct MockServerKnobTests {
    let server = MockServer()

    private func signInGuard() async throws -> MockResponse {
        try await server.send("POST", "/guard/session", json: #"{"gateId":"\#(Demo.gateId)","pin":"\#(Demo.guardPin)"}"#)
    }

    @Test("failNext fails exactly that many requests, then the server recovers")
    func failsExactlyNRequests() async throws {
        await server.failNext(2, status: 503)

        let first = try await signInGuard()
        let second = try await signInGuard()
        let third = try await signInGuard()

        #expect(first.status == 503)
        #expect(first.errorCode == "injected_failure")
        #expect(second.status == 503)
        #expect(third.status == 200)
    }

    @Test("While offline every request fails with no connectivity, until switched back")
    func offlineModeFailsUntilCleared() async throws {
        await server.setOffline(true)

        let error = await #expect(throws: URLError.self) {
            try await signInGuard()
        }
        #expect(error?.code == .notConnectedToInternet)

        await server.setOffline(false)
        #expect(try await signInGuard().status == 200)
    }

    @Test("An unknown route is a 404")
    func unknownRoute() async throws {
        let response = try await server.send("GET", "/nope")

        #expect(response.status == 404)
    }
}
