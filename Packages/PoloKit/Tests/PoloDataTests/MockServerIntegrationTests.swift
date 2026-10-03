import Foundation
import PoloData
import PoloMockServer
import Testing

/// Holds the session token between calls, like the app's session store will.
private actor TokenBox {
    var token: String?

    func set(_ token: String) {
        self.token = token
    }
}

struct MockServerIntegrationTests {
    @Test("A member signs in with OTP and fetches their profile through the full stack")
    func signInThenFetchProfile() async throws {
        let server = MockServer()
        let tokens = TokenBox()
        let client = HTTPAPIClient(session: server.makeSession(), baseURL: URL(string: "https://api.poloclub.test")!) {
            await tokens.token
        }

        try await client.send(PoloAPI.requestOTP(phone: "+27820000001"))
        let session = try await client.send(PoloAPI.verifyOTP(phone: "+27820000001", code: MockServer.demoOTP))
        await tokens.set(session.token)
        let member = try await client.send(PoloAPI.me)

        #expect(member.id == session.memberId)
        #expect(member.fullName == "Thandi Mokoena")
    }
}
