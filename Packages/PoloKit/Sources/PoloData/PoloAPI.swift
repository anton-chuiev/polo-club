import CryptoKit
import Foundation
import PoloDomain
import PoloSecurity

/// The club API surface. Each feature adds its endpoints here.
public enum PoloAPI {
    // MARK: - Auth

    public static func requestOTP(phone: String) -> Endpoint<Void> {
        Endpoint(method: .post, path: "/auth/otp/request", body: OTPRequestDTO(phone: phone), requiresAuth: false)
    }

    public static func verifyOTP(phone: String, code: String) -> Endpoint<MemberSession> {
        Endpoint(
            method: .post, path: "/auth/otp/verify",
            body: OTPVerifyRequestDTO(phone: phone, code: code),
            requiresAuth: false, dto: MemberSessionDTO.self
        ) { $0.toDomain() }
    }

    public static func guardSession(gateId: String, pin: String) -> Endpoint<GuardSession> {
        Endpoint(
            method: .post, path: "/guard/session",
            body: GuardSessionRequestDTO(gateId: gateId, pin: pin),
            requiresAuth: false, dto: GuardSessionDTO.self
        ) { $0.toDomain() }
    }

    /// Used only by `HTTPAPIClient` when an access token is rejected.
    static func refresh(refreshToken: String) -> Endpoint<AuthTokens> {
        Endpoint(
            method: .post, path: "/auth/refresh",
            body: RefreshRequestDTO(refreshToken: refreshToken),
            requiresAuth: false, dto: AuthTokensDTO.self
        ) { $0.toDomain() }
    }

    // MARK: - Member

    public static var me: Endpoint<Member> {
        Endpoint(method: .get, path: "/members/me", requiresAuth: true, dto: MemberDTO.self) { try $0.toDomain() }
    }

    public static func credential(devicePublicKey: Curve25519.Signing.PublicKey) -> Endpoint<SignedCredential> {
        Endpoint(
            method: .post, path: "/passes/credential",
            body: CredentialRequestDTO(devicePublicKey: devicePublicKey.rawRepresentation),
            requiresAuth: true, dto: CredentialDTO.self
        ) { $0.toDomain() }
    }

    /// Upcoming events (not yet ended), soonest first.
    public static var events: Endpoint<[ClubEvent]> {
        Endpoint(method: .get, path: "/events", requiresAuth: true, dto: [ClubEventDTO].self) { try $0.map { try $0.toDomain() } }
    }

    /// The club's announcements, newest first.
    public static var announcements: Endpoint<[Announcement]> {
        Endpoint(method: .get, path: "/announcements", requiresAuth: true, dto: [AnnouncementDTO].self) { try $0.map { try $0.toDomain() } }
    }

    // MARK: - Sponsorship

    /// The member's guests from the start of this month on, each with a credential bound to `devicePublicKey`.
    /// Mapped by `SponsorshipRepository`, which verifies the credentials first.
    package static func sponsorships(devicePublicKey: Curve25519.Signing.PublicKey) -> Endpoint<SponsorshipListDTO> {
        Endpoint(
            method: .get, path: "/sponsorships",
            query: [URLQueryItem(name: "deviceKey", value: devicePublicKey.rawRepresentation.hexString)],
            requiresAuth: true, dto: SponsorshipListDTO.self
        ) { $0 }
    }

    /// 409 when the month's limit is reached; 422 `invalid_visit_date` / `invalid_guest_name`.
    package static func sponsor(
        guestName: String, visitDate: Date, devicePublicKey: Curve25519.Signing.PublicKey
    ) -> Endpoint<SponsorshipDTO> {
        Endpoint(
            method: .post, path: "/sponsorships",
            body: SponsorshipRequestDTO(
                guestName: guestName,
                visitDate: ClubDay.string(from: visitDate),
                devicePublicKey: devicePublicKey.rawRepresentation
            ),
            requiresAuth: true, dto: SponsorshipDTO.self
        ) { $0 }
    }

    /// 409 once the visit day has started; 404 when there's no such guest (already cancelled).
    package static func cancelSponsorship(id: UUID) -> Endpoint<Void> {
        Endpoint(method: .delete, path: "/sponsorships/\(id.uuidString)", requiresAuth: true)
    }

    // MARK: - Consent

    /// Public: the policy text isn't personal data.
    public static var consentPolicy: Endpoint<ConsentPolicy> {
        Endpoint(method: .get, path: "/consent/policy", requiresAuth: false, dto: ConsentPolicyDTO.self) { try $0.toDomain() }
    }

    /// 404 when the member hasn't agreed to anything yet.
    public static var myConsent: Endpoint<ConsentRecord> {
        Endpoint(method: .get, path: "/members/me/consent", requiresAuth: true, dto: ConsentRecordDTO.self) { $0.toDomain() }
    }

    /// Records the member's choice for `version`. Without a required purpose it's a withdrawal: the server revokes
    /// the member's pass and upcoming guest passes. 409 when `version` is no longer current.
    public static func acceptConsent(_ purposes: Set<ConsentPurpose>, version: Int) -> Endpoint<ConsentRecord> {
        Endpoint(
            method: .put, path: "/members/me/consent",
            body: ConsentAcceptRequestDTO(version: version, grantedPurposes: purposes),
            requiresAuth: true, dto: ConsentRecordDTO.self
        ) { $0.toDomain() }
    }

    // MARK: - Account

    /// Everything the club holds about the member, as a JSON document meant for the member — passed through unparsed.
    public static var dataExport: Endpoint<Data> {
        Endpoint(method: .get, path: "/members/me/export", requiresAuth: true) { $0 }
    }

    /// Erases the member's personal data; their tokens stop working.
    public static var deleteAccount: Endpoint<Void> {
        Endpoint(method: .delete, path: "/members/me", requiresAuth: true)
    }

    // MARK: - Guard

    public static func revocations(since cursor: Int) -> Endpoint<RevocationList> {
        Endpoint(
            method: .get, path: "/revocations",
            query: [URLQueryItem(name: "since", value: String(cursor))],
            requiresAuth: true, dto: RevocationListDTO.self
        ) { $0.toDomain() }
    }

    public static func uploadScanEvents(_ events: [ScanEvent]) -> Endpoint<ScanUploadResult> {
        Endpoint(
            method: .post, path: "/scan-events",
            body: ScanUploadRequestDTO(events: events.map(ScanEventDTO.init)),
            requiresAuth: true, dto: ScanUploadResultDTO.self
        ) { $0.toDomain() }
    }
}
