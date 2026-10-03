import Foundation
import os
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

    @Test("Every change of the tokens is reported, and an unchanged pair isn't")
    func reportsTokenChanges() async throws {
        let changes = TokenChanges()
        let session = AuthSession { changes.append($0) }

        await session.start(.stale)
        await session.start(.stale)
        _ = try await session.accessToken(replacing: AuthTokens.stale.accessToken) { _ throws(APIError) in .fresh }
        await session.end()

        #expect(changes.all == [.stale, .fresh, nil])
    }

    @Test("A rejected refresh token reports the session as ended")
    func rejectedRefreshReportsEnd() async {
        let changes = TokenChanges()
        let session = AuthSession(tokens: .stale) { changes.append($0) }

        _ = try? await session.accessToken(replacing: AuthTokens.stale.accessToken) { _ throws(APIError) in
            throw .unauthorized
        }

        #expect(changes.all == [nil])
    }
}

/// Collects `AuthSession.onChange` calls, which arrive on the session's actor.
private final class TokenChanges: Sendable {
    private let storage = OSAllocatedUnfairLock<[AuthTokens?]>(initialState: [])

    var all: [AuthTokens?] { storage.withLock { $0 } }

    func append(_ tokens: AuthTokens?) {
        storage.withLock { $0.append(tokens) }
    }
}
