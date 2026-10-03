import Foundation
import PoloData
import Testing
@testable import PoloMockServer

struct MockServerRefreshTests {
    let server = MockServer()

    @Test("Expiring access tokens rejects them, and a refresh issues a working pair")
    func refreshAfterExpiry() async throws {
        let session = try await server.signInMember().decoded(MemberSessionDTO.self)

        await server.expireAccessTokens()
        let expired = try await server.send("GET", "/members/me", token: session.accessToken)
        let refreshed = try await server.refresh(session.refreshToken).decoded(AuthTokensDTO.self)
        let retried = try await server.send("GET", "/members/me", token: refreshed.accessToken)

        #expect(expired.status == 401)
        #expect(retried.status == 200)
    }

    @Test("A refresh token is single-use")
    func refreshTokenRotates() async throws {
        let session = try await server.signInGuard().decoded(GuardSessionDTO.self)

        let first = try await server.refresh(session.refreshToken)
        let reused = try await server.refresh(session.refreshToken)

        #expect(first.status == 200)
        #expect(reused.status == 401)
        #expect(reused.errorCode == "refresh_token_invalid")
    }

    @Test("An access token can't be used as a refresh token")
    func rejectsAccessTokenAsRefresh() async throws {
        let response = try await server.refresh(Demo.memberToken)

        #expect(response.status == 401)
    }
}
