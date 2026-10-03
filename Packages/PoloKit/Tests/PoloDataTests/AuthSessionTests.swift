import Foundation
import PoloData
import Testing

struct AuthSessionTests {
    @Test("A token already replaced by another request is returned without refreshing")
    func returnsNewerTokenWithoutRefresh() async throws {
        let session = AuthSession(tokens: .fresh)

        let token = try await session.accessToken(replacing: AuthTokens.stale.accessToken) { _ throws(APIError) in
            Issue.record("Refresh must not run when the session already holds a newer token")
            return .fresh
        }

        #expect(token == AuthTokens.fresh.accessToken)
    }

    @Test("Without a session there's nothing to refresh")
    func noSessionIsUnauthorized() async {
        let session = AuthSession()

        await #expect(throws: APIError.unauthorized) {
            try await session.accessToken(replacing: "any") { _ throws(APIError) in .fresh }
        }
    }

    @Test("Signing out during a refresh discards its result")
    func endDuringRefreshWins() async throws {
        let session = AuthSession(tokens: .stale)
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let release = Gate()

        let refreshing = Task {
            try await session.accessToken(replacing: AuthTokens.stale.accessToken) { _ throws(APIError) in
                startedContinuation.yield()
                await release.wait()
                return .fresh
            }
        }
        for await _ in started { break }
        await session.end()
        await release.open()

        await #expect(throws: APIError.unauthorized) {
            try await refreshing.value
        }
        #expect(await session.tokens == nil)
    }
}
