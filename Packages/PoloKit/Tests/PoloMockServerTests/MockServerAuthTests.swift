import Foundation
import PoloData
import Testing
@testable import PoloMockServer

struct MockServerAuthTests {
    let server = MockServer()

    @Test("The demo code after a requested OTP signs the member in")
    func signsInWithDemoCode() async throws {
        let response = try await server.signInMember()

        #expect(response.status == 200)
        let session = try response.decoded(MemberSessionDTO.self)
        #expect(session.memberId == Demo.memberId)
        #expect(session.accessToken == Demo.memberToken)
    }

    @Test("A wrong code is rejected")
    func rejectsWrongCode() async throws {
        _ = try await server.send("POST", "/auth/otp/request", json: #"{"phone":"\#(Demo.memberPhone)"}"#)

        let response = try await server.send("POST", "/auth/otp/verify", json: #"{"phone":"\#(Demo.memberPhone)","code":"000000"}"#)

        #expect(response.status == 401)
        #expect(response.errorCode == "otp_invalid")
    }

    @Test("A code can't be verified without requesting it first")
    func rejectsUnrequestedCode() async throws {
        let response = try await server.send("POST", "/auth/otp/verify", json: #"{"phone":"\#(Demo.memberPhone)","code":"123456"}"#)

        #expect(response.status == 401)
    }

    @Test("Requesting a code for an unknown phone looks the same but never signs in")
    func unknownPhoneIsIndistinguishable() async throws {
        let request = try await server.send("POST", "/auth/otp/request", json: #"{"phone":"+27829999999"}"#)
        let verify = try await server.send("POST", "/auth/otp/verify", json: #"{"phone":"+27829999999","code":"123456"}"#)

        #expect(request.status == 204)
        #expect(verify.status == 401)
    }

    @Test("A guard signs in with the gate's PIN")
    func guardSignsIn() async throws {
        let response = try await server.send("POST", "/guard/session", json: #"{"gateId":"\#(Demo.gateId)","pin":"\#(Demo.guardPin)"}"#)

        #expect(response.status == 200)
        #expect(try response.decoded(GuardSessionDTO.self).accessToken == Demo.guardToken)
    }

    @Test("A wrong PIN is rejected")
    func rejectsWrongPin() async throws {
        let response = try await server.send("POST", "/guard/session", json: #"{"gateId":"\#(Demo.gateId)","pin":"0000"}"#)

        #expect(response.status == 401)
        #expect(response.errorCode == "pin_invalid")
    }

    @Test(
        "Endpoints reject a request without a token",
        arguments: [("GET", "/members/me"), ("GET", "/revocations"), ("POST", "/scan-events")]
    )
    func rejectsMissingToken(method: String, path: String) async throws {
        let response = try await server.send(method, path, json: #"{"events":[]}"#)

        #expect(response.status == 401)
    }

    @Test(
        "A valid token of the other role is forbidden, not unauthorized",
        arguments: [
            ("GET", "/members/me", Demo.guardToken),
            ("GET", "/revocations", Demo.memberToken),
            ("POST", "/scan-events", Demo.memberToken),
        ]
    )
    func forbidsOtherRole(method: String, path: String, token: String) async throws {
        let response = try await server.send(method, path, token: token, json: #"{"events":[]}"#)

        #expect(response.status == 403)
        #expect(response.errorCode == "forbidden")
    }

    @Test("A guard token for an unknown gate is rejected")
    func rejectsUnknownGate() async throws {
        let response = try await server.send("GET", "/revocations", token: "access:guard.back-door:0")

        #expect(response.status == 401)
    }

    @Test("A member token returns that member's profile")
    func returnsOwnProfile() async throws {
        let response = try await server.send("GET", "/members/me", token: Demo.memberToken)

        #expect(try response.decoded(MemberDTO.self).id == Demo.memberId)
    }
}
