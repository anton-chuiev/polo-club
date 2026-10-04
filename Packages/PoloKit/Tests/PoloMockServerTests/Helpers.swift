import Foundation
import PoloData
@testable import PoloMockServer

/// Ids from the bundled demo fixtures.
enum Demo {
    static let memberId = UUID(uuidString: "6F1C2D3E-0001-4A5B-9C8D-000000000001")!
    static let memberPhone = "+27820000001"
    static let memberToken = "access:member.6F1C2D3E-0001-4A5B-9C8D-000000000001:0"
    static let passId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000001")!
    static let jamesToken = "access:member.6F1C2D3E-0001-4A5B-9C8D-000000000002:0"
    static let jamesPassId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000002")!
    /// James's old pass, revoked in the seed (lost card).
    static let revokedPassId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000003")!
    static let gateId = "main-gate"
    static let guardPin = "4321"
    static let guardToken = "access:guard.main-gate:0"
    /// Inside every demo pass's validity interval.
    static let now = ISO8601DateFormatter().date(from: "2026-10-03T10:00:15Z")!
}

extension MockServer {
    /// Sends raw wire JSON, the way a client would.
    func send(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        token: String? = nil,
        json: String? = nil
    ) async throws -> MockResponse {
        let headers = token.map { ["Authorization": "Bearer \($0)"] } ?? [:]
        return try await handle(MockRequest(method: method, path: path, query: query, headers: headers, body: json.map { Data($0.utf8) }))
    }

    func signInGuard() async throws -> MockResponse {
        try await send("POST", "/guard/session", json: #"{"gateId":"\#(Demo.gateId)","pin":"\#(Demo.guardPin)"}"#)
    }

    func refresh(_ refreshToken: String) async throws -> MockResponse {
        try await send("POST", "/auth/refresh", json: #"{"refreshToken":"\#(refreshToken)"}"#)
    }

    func signInMember() async throws -> MockResponse {
        _ = try await send("POST", "/auth/otp/request", json: #"{"phone":"\#(Demo.memberPhone)"}"#)
        return try await send("POST", "/auth/otp/verify", json: #"{"phone":"\#(Demo.memberPhone)","code":"123456"}"#)
    }
}

extension MockResponse {
    func decoded<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: body)
    }

    var errorCode: String? {
        try? decoded(ErrorEnvelopeDTO.self).error.code
    }
}
