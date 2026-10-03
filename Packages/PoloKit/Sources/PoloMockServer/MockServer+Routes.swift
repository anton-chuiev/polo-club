import CryptoKit
import Foundation
import PoloData
import PoloDomain

/// Who a bearer token belongs to.
enum Principal: Equatable {
    case member(UUID)
    case `guard`(gateId: String)

    /// DEMO: tokens just encode the principal, so a session survives an app relaunch even though
    /// the in-memory server doesn't. A real server issues opaque, expiring tokens.
    var token: String {
        switch self {
        case .member(let id): "member.\(id.uuidString)"
        case .guard(let gateId): "guard.\(gateId)"
        }
    }

    init?(authorization: String?) {
        guard let token = authorization?.split(separator: " ").last else { return nil }
        let parts = token.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "member":
            guard let id = UUID(uuidString: parts[1]) else { return nil }
            self = .member(id)
        case "guard":
            self = .guard(gateId: parts[1])
        default:
            return nil
        }
    }
}

extension MockServer {
    func route(_ request: MockRequest) -> MockResponse {
        switch (request.method, request.path) {
        case ("POST", "/auth/otp/request"): requestOTP(request)
        case ("POST", "/auth/otp/verify"): verifyOTP(request)
        case ("POST", "/guard/session"): guardSession(request)
        case ("GET", "/members/me"): withMember(request) { me(memberId: $0) }
        case ("POST", "/passes/credential"): withMember(request) { credential(request, memberId: $0) }
        case ("GET", "/revocations"): withGuard(request) { revocations(request) }
        case ("POST", "/scan-events"): withGuard(request) { uploadScanEvents(request) }
        default: .error(status: 404, code: "not_found", message: "No route for \(request.method) \(request.path).")
        }
    }

    // MARK: - Auth

    /// Always 204, so the endpoint doesn't reveal which phone numbers belong to members.
    private func requestOTP(_ request: MockRequest) -> MockResponse {
        guard let body = decode(OTPRequestDTO.self, from: request) else { return .badRequest }
        if phones[body.phone] != nil {
            otpRequested.insert(body.phone)
        }
        return .noContent
    }

    private func verifyOTP(_ request: MockRequest) -> MockResponse {
        guard let body = decode(OTPVerifyRequestDTO.self, from: request) else { return .badRequest }
        guard otpRequested.contains(body.phone), body.code == Self.demoOTP, let memberId = phones[body.phone] else {
            return .error(status: 401, code: "otp_invalid", message: "The code is incorrect or has expired.")
        }
        otpRequested.remove(body.phone)
        return .encoding(MemberSessionDTO(token: Principal.member(memberId).token, memberId: memberId))
    }

    private func guardSession(_ request: MockRequest) -> MockResponse {
        guard let body = decode(GuardSessionRequestDTO.self, from: request) else { return .badRequest }
        guard guardPins[body.gateId] == body.pin else {
            return .error(status: 401, code: "pin_invalid", message: "Unknown gate or wrong PIN.")
        }
        return .encoding(GuardSessionDTO(token: Principal.guard(gateId: body.gateId).token, gateId: body.gateId))
    }

    // MARK: - Member

    private func me(memberId: UUID) -> MockResponse {
        guard let member = members[memberId] else { return .unauthorized }
        return .encoding(MemberDTO(member))
    }

    private func credential(_ request: MockRequest, memberId: UUID) -> MockResponse {
        guard let body = decode(CredentialRequestDTO.self, from: request),
              let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: body.devicePublicKey)
        else { return .badRequest }
        guard let pass = passes.first(where: { $0.memberId == memberId && $0.kind == .member }) else {
            return .error(status: 404, code: "pass_not_found", message: "This member has no active pass.")
        }
        guard let credential = try? issuer.issue(pass: pass, devicePublicKey: deviceKey) else {
            return .error(status: 500, code: "issue_failed", message: "The credential couldn't be issued.")
        }
        return .encoding(CredentialDTO(credential))
    }

    // MARK: - Guard

    private func revocations(_ request: MockRequest) -> MockResponse {
        let since = request.query["since"].flatMap(Int.init) ?? 0
        let passIds = revocations.filter { $0.cursor > since }.map(\.passId)
        return .encoding(RevocationListDTO(passIds: passIds, cursor: revocationCursor))
    }

    /// Append-only and idempotent: an event id seen before is reported as a duplicate and not stored again.
    private func uploadScanEvents(_ request: MockRequest) -> MockResponse {
        guard let body = decode(ScanUploadRequestDTO.self, from: request),
              let events = try? body.events.map({ try $0.toDomain() })
        else { return .badRequest }

        var accepted: [UUID] = []
        var duplicates: [UUID] = []
        for event in events {
            if scanEvents[event.id] == nil {
                scanEvents[event.id] = event
                accepted.append(event.id)
            } else {
                duplicates.append(event.id)
            }
        }
        return .encoding(ScanUploadResultDTO(accepted: accepted, duplicates: duplicates))
    }

    // MARK: - Helpers

    private func withMember(_ request: MockRequest, _ handler: (UUID) -> MockResponse) -> MockResponse {
        guard case .member(let id) = Principal(authorization: request.header("Authorization")) else {
            return .unauthorized
        }
        return handler(id)
    }

    private func withGuard(_ request: MockRequest, _ handler: () -> MockResponse) -> MockResponse {
        guard case .guard(let gateId) = Principal(authorization: request.header("Authorization")),
              guardPins[gateId] != nil
        else { return .unauthorized }
        return handler()
    }

    private func decode<T: Decodable>(_ type: T.Type, from request: MockRequest) -> T? {
        guard let body = request.body else { return nil }
        return try? JSONCoding.decoder.decode(T.self, from: body)
    }
}

private extension MockResponse {
    static let badRequest = MockResponse.error(status: 400, code: "bad_request", message: "The request body is invalid.")
    static let unauthorized = MockResponse.error(status: 401, code: "unauthorized", message: "Sign in to continue.")
}
