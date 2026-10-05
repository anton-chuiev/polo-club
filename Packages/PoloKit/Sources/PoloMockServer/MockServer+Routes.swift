import CryptoKit
import Foundation
import PoloData
import PoloDomain

/// Who a token belongs to.
enum Principal: Hashable {
    case member(UUID)
    case `guard`(gateId: String)

    var tokenComponent: String {
        switch self {
        case .member(let id): "member.\(id.uuidString)"
        case .guard(let gateId): "guard.\(gateId)"
        }
    }

    init?(tokenComponent: Substring) {
        let parts = tokenComponent.split(separator: ".", maxSplits: 1).map(String.init)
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

/// DEMO token format: `access:<principal>:<epoch>` and `refresh:<principal>:<nonce>`.
/// Readable so sessions survive an app relaunch with a fresh in-memory server; a real server issues
/// opaque, signed tokens.
enum DemoToken {
    static func parse(_ token: String, kind: String) -> (principal: Principal, tail: String)? {
        let parts = token.split(separator: ":")
        guard parts.count == 3, parts[0] == kind, let principal = Principal(tokenComponent: parts[1]) else { return nil }
        return (principal, String(parts[2]))
    }
}

extension MockServer {
    func route(_ request: MockRequest) -> MockResponse {
        switch (request.method, request.path) {
        case ("POST", "/auth/otp/request"): requestOTP(request)
        case ("POST", "/auth/otp/verify"): verifyOTP(request)
        case ("POST", "/guard/session"): guardSession(request)
        case ("POST", "/auth/refresh"): refresh(request)
        case ("GET", "/members/me"): withMember(request) { me(memberId: $0) }
        case ("POST", "/passes/credential"): withMember(request) { credential(request, memberId: $0) }
        case ("GET", "/events"): withMember(request) { _ in upcomingEvents() }
        case ("GET", "/announcements"): withMember(request) { _ in latestAnnouncements() }
        case ("GET", "/consent/policy"): .encoding(ConsentPolicyDTO(consentPolicy))
        case ("GET", "/members/me/consent"): withMember(request) { consent(memberId: $0) }
        case ("PUT", "/members/me/consent"): withMember(request) { acceptConsent(request, memberId: $0) }
        case ("GET", "/revocations"): withGuard(request) { revocations(request) }
        case ("POST", "/scan-events"): withGuard(request) { uploadScanEvents(request) }
        case ("GET", "/sponsorships"): withMember(request) { listSponsorships(request, memberId: $0) }
        case ("POST", "/sponsorships"): withMember(request) { createSponsorship(request, memberId: $0) }
        case ("DELETE", let path) where path.hasPrefix("/sponsorships/"):
            withMember(request) { cancelSponsorship(id: path.dropFirst("/sponsorships/".count), memberId: $0) }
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
        return .encoding(MemberSessionDTO(tokens: issueTokens(for: .member(memberId)), memberId: memberId))
    }

    private func guardSession(_ request: MockRequest) -> MockResponse {
        guard let body = decode(GuardSessionRequestDTO.self, from: request) else { return .badRequest }
        guard guardPins[body.gateId] == body.pin else {
            return .error(status: 401, code: "pin_invalid", message: "Unknown gate or wrong PIN.")
        }
        return .encoding(GuardSessionDTO(tokens: issueTokens(for: .guard(gateId: body.gateId)), gateId: body.gateId))
    }

    /// Rotates the pair: the presented refresh token is spent, so a second use is rejected.
    private func refresh(_ request: MockRequest) -> MockResponse {
        guard let body = decode(RefreshRequestDTO.self, from: request) else { return .badRequest }
        guard let (principal, _) = DemoToken.parse(body.refreshToken, kind: "refresh"),
              isKnown(principal),
              !consumedRefreshTokens.contains(body.refreshToken)
        else {
            return .error(status: 401, code: "refresh_token_invalid", message: "Sign in again.")
        }
        consumedRefreshTokens.insert(body.refreshToken)
        return .encoding(issueTokens(for: principal))
    }

    private func issueTokens(for principal: Principal) -> AuthTokensDTO {
        AuthTokensDTO(
            accessToken: "access:\(principal.tokenComponent):\(accessEpoch)",
            refreshToken: "refresh:\(principal.tokenComponent):\(UUID().uuidString)"
        )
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
        let revoked = Set(revocations.map(\.passId))
        guard let pass = passes.first(where: { $0.memberId == memberId && $0.kind == .member && !revoked.contains($0.id) }) else {
            return .error(status: 404, code: "pass_not_found", message: "This member has no active pass.")
        }
        guard let credential = try? issuer.issue(pass: pass, devicePublicKey: deviceKey) else { return .issueFailed }
        return .encoding(CredentialDTO(credential))
    }

    // MARK: - Schedule

    /// Events that haven't ended yet, soonest first.
    private func upcomingEvents() -> MockResponse {
        let now = now()
        let upcoming = events.filter { $0.end > now }.sorted { $0.start < $1.start }
        return .encoding(upcoming.map(ClubEventDTO.init))
    }

    // MARK: - Updates

    /// The feed, newest first. Pinning is the app's concern: the server only orders by date.
    private func latestAnnouncements() -> MockResponse {
        .encoding(announcements.sorted { $0.publishedAt > $1.publishedAt }.map(AnnouncementDTO.init))
    }

    // MARK: - Consent

    private func consent(memberId: UUID) -> MockResponse {
        guard let record = consents[memberId] else {
            return .error(status: 404, code: "consent_not_found", message: "No consent recorded yet.")
        }
        return .encoding(ConsentRecordDTO(record))
    }

    private func acceptConsent(_ request: MockRequest, memberId: UUID) -> MockResponse {
        guard let body = decode(ConsentAcceptRequestDTO.self, from: request),
              let purposes = try? body.purposes()
        else { return .badRequest }
        guard body.version == consentPolicy.version else {
            return .error(status: 409, code: "consent_version_outdated", message: "The consent policy has changed.")
        }
        guard consentPolicy.requiredPurposes.isSubset(of: purposes) else {
            return .error(status: 422, code: "consent_required_missing", message: "Required purposes weren't granted.")
        }
        let record = ConsentRecord(version: body.version, grantedPurposes: purposes, recordedAt: Date())
        consents[memberId] = record
        return .encoding(ConsentRecordDTO(record))
    }

    // MARK: - Sponsorship

    /// The member's guests from the start of this club month on — what the month's allowance is counted from —
    /// each with a credential bound to the device key in the query.
    private func listSponsorships(_ request: MockRequest, memberId: UUID) -> MockResponse {
        guard let deviceKey = request.query["deviceKey"].flatMap(Data.init(hexString:)).flatMap(Self.publicKey) else {
            return .badRequest
        }
        let monthStart = Calendar.club.dateInterval(of: .month, for: now())?.start ?? now()
        let listed = activeSponsorships(of: memberId)
            .filter { $0.visitDate >= monthStart }
            .sorted { $0.visitDate < $1.visitDate }
        do {
            let dtos = try listed.map { try sponsorshipDTO($0, deviceKey: deviceKey) }
            return .encoding(SponsorshipListDTO(policy: sponsorshipPolicy, sponsorships: dtos))
        } catch {
            return .issueFailed
        }
    }

    private func createSponsorship(_ request: MockRequest, memberId: UUID) -> MockResponse {
        guard let body = decode(SponsorshipRequestDTO.self, from: request),
              let deviceKey = Self.publicKey(body.devicePublicKey)
        else { return .badRequest }
        let guestName = body.guestName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...Sponsorship.maxGuestNameLength).contains(guestName.count) else {
            return .error(status: 422, code: "invalid_guest_name", message: "Enter your guest's full name.")
        }
        guard let visitDate = ClubDay.date(from: body.visitDate),
              sponsorshipPolicy.isBookable(visitDate, now: now())
        else {
            return .error(status: 422, code: "invalid_visit_date", message: "Guests can be booked from today up to two months ahead.")
        }
        guard sponsorshipPolicy.remaining(after: activeSponsorships(of: memberId), inMonthOf: visitDate) > 0 else {
            return .error(status: 409, code: "limit_reached", message: "No guest passes left for that month.")
        }

        let nextDay = Calendar.club.date(byAdding: .day, value: 1, to: visitDate) ?? visitDate.addingTimeInterval(86_400)
        // The guest isn't a member, so the pass is issued to a fresh guest id.
        let pass = Pass(id: UUID(), memberId: UUID(), kind: .guest(sponsorId: memberId), validFrom: visitDate, validUntil: nextDay)
        let sponsorship = Sponsorship(id: UUID(), guestName: guestName, pass: pass)
        do {
            let dto = try sponsorshipDTO(sponsorship, deviceKey: deviceKey)
            sponsorships.append(SponsorshipRecord(sponsorship: sponsorship, sponsorId: memberId))
            return .encoding(dto, status: 201)
        } catch {
            return .issueFailed
        }
    }

    /// Revokes the guest pass, so gates deny it after their next sync, and frees its slot.
    private func cancelSponsorship(id: Substring, memberId: UUID) -> MockResponse {
        guard let index = sponsorships.firstIndex(where: {
            $0.sponsorship.id.uuidString == id.uppercased() && $0.sponsorId == memberId && !$0.isCancelled
        }) else {
            return .error(status: 404, code: "sponsorship_not_found", message: "No such guest.")
        }
        guard sponsorshipPolicy.canCancel(sponsorships[index].sponsorship, now: now()) else {
            return .error(status: 409, code: "visit_started", message: "The visit day has started; the pass can't be cancelled.")
        }
        sponsorships[index].isCancelled = true
        revoke(passId: sponsorships[index].sponsorship.pass.id)
        return .noContent
    }

    private func activeSponsorships(of memberId: UUID) -> [Sponsorship] {
        sponsorships.filter { $0.sponsorId == memberId && !$0.isCancelled }.map(\.sponsorship)
    }

    private func sponsorshipDTO(_ sponsorship: Sponsorship, deviceKey: Curve25519.Signing.PublicKey) throws -> SponsorshipDTO {
        let credential = try issuer.issue(pass: sponsorship.pass, devicePublicKey: deviceKey)
        return SponsorshipDTO(id: sponsorship.id, guestName: sponsorship.guestName, credential: credential)
    }

    private static func publicKey(_ raw: Data) -> Curve25519.Signing.PublicKey? {
        try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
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

    /// 401 means "who are you?" (the client refreshes its token); 403 means "not for your role" (it must not).
    private func withMember(_ request: MockRequest, _ handler: (UUID) -> MockResponse) -> MockResponse {
        switch authenticate(request) {
        case .member(let id): handler(id)
        case .guard: .forbidden
        case nil: .unauthorized
        }
    }

    private func withGuard(_ request: MockRequest, _ handler: () -> MockResponse) -> MockResponse {
        switch authenticate(request) {
        case .guard: handler()
        case .member: .forbidden
        case nil: .unauthorized
        }
    }

    /// The principal behind a current-epoch access token, if it still exists.
    private func authenticate(_ request: MockRequest) -> Principal? {
        guard let token = request.header("Authorization")?.split(separator: " ").last,
              let (principal, epoch) = DemoToken.parse(String(token), kind: "access"),
              epoch == String(accessEpoch),
              isKnown(principal)
        else { return nil }
        return principal
    }

    private func isKnown(_ principal: Principal) -> Bool {
        switch principal {
        case .member(let id): members[id] != nil
        case .guard(let gateId): guardPins[gateId] != nil
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from request: MockRequest) -> T? {
        guard let body = request.body else { return nil }
        return try? JSONCoding.decoder.decode(T.self, from: body)
    }
}

private extension MockResponse {
    static let badRequest = MockResponse.error(status: 400, code: "bad_request", message: "The request body is invalid.")
    static let unauthorized = MockResponse.error(status: 401, code: "unauthorized", message: "Sign in to continue.")
    static let forbidden = MockResponse.error(status: 403, code: "forbidden", message: "Not available for this account.")
    static let issueFailed = MockResponse.error(status: 500, code: "issue_failed", message: "The credential couldn't be issued.")
}
