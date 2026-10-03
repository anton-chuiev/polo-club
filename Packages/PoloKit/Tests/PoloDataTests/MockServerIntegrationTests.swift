import Foundation
import PoloData
import PoloMockServer
import Testing

struct MockServerIntegrationTests {
    let server = MockServer()
    let auth = AuthSession()

    var client: HTTPAPIClient {
        HTTPAPIClient(session: server.makeSession(), baseURL: URL(string: "https://api.poloclub.test")!, auth: auth)
    }

    @Test("A member signs in with OTP and fetches their profile through the full stack")
    func signInThenFetchProfile() async throws {
        let client = client

        try await client.send(PoloAPI.requestOTP(phone: "+27820000001"))
        let session = try await client.send(PoloAPI.verifyOTP(phone: "+27820000001", code: MockServer.demoOTP))
        await auth.start(session.tokens)
        let member = try await client.send(PoloAPI.me)

        #expect(member.id == session.memberId)
        #expect(member.fullName == "Thandi Mokoena")
    }

    @Test("An access token expired on the server is refreshed transparently")
    func refreshesExpiredTokenTransparently() async throws {
        let client = client
        try await client.send(PoloAPI.requestOTP(phone: "+27820000001"))
        let session = try await client.send(PoloAPI.verifyOTP(phone: "+27820000001", code: MockServer.demoOTP))
        await auth.start(session.tokens)

        await server.expireAccessTokens()
        let member = try await client.send(PoloAPI.me)

        #expect(member.id == session.memberId)
        #expect(await auth.tokens != session.tokens)
    }

    @Test("A member agrees to the current policy and the server keeps the record")
    func acceptsConsentThroughFullStack() async throws {
        let client = client
        try await client.send(PoloAPI.requestOTP(phone: "+27820000001"))
        let session = try await client.send(PoloAPI.verifyOTP(phone: "+27820000001", code: MockServer.demoOTP))
        await auth.start(session.tokens)
        let repository = ConsentRepository(api: client)

        #expect(try await repository.record() == nil)
        let policy = try await repository.policy()
        let accepted = try await repository.accept(policy.requiredPurposes, version: policy.version)

        #expect(policy.isSatisfied(by: accepted))
        #expect(try await repository.record() == accepted)
    }
}
