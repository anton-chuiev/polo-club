import Foundation
import PoloDomain
import PoloSecurity

/// The demo "backend": a stateful in-process server reached through `URLSession` + `MockURLProtocol`.
/// State lives in memory and resets on every launch.
public actor MockServer {
    /// DEMO FIXTURE — every OTP sign-in accepts this code.
    public static let demoOTP = "123456"

    private let sleep: @Sendable (Duration) async throws -> Void
    /// What "upcoming" is measured against — inject a fixed date in tests.
    let now: @Sendable () -> Date
    let issuer = PassIssuer(signingKey: DemoIssuerKey.privateKey)

    public private(set) var latency: Duration
    public private(set) var isOffline = false
    private var injectedFailures: (remaining: Int, status: Int)?

    var members: [UUID: Member]
    var phones: [String: UUID]
    var passes: [Pass]
    let guardPins: [String: String]
    var otpRequested: Set<String> = []
    /// Access tokens embed the epoch they were issued in; bumping it invalidates all of them at once.
    var accessEpoch = 0
    /// Refresh tokens are single-use. DEMO: kept in memory only, so they're forgotten on relaunch.
    var consumedRefreshTokens: Set<String> = []
    /// Append-only; each entry's cursor is the server version at which the pass was revoked.
    var revocations: [(cursor: Int, passId: UUID)] = []
    var revocationCursor = 0
    var scanEvents: [UUID: ScanEvent] = [:]
    var consentPolicy: ConsentPolicy
    /// Each member's consent history, oldest first — append-only, a withdrawal is a record too.
    /// DEMO: in memory only, so it's forgotten on relaunch.
    var consents: [UUID: [ConsentRecord]] = [:]
    /// The pass revoked when a member withdrew club access, replaced if they agree again.
    var passesRevokedByWithdrawal: [UUID: Pass] = [:]
    let events: [ClubEvent]
    let announcements: [Announcement]
    let sponsorshipPolicy = SponsorshipPolicy.club
    /// Every guest pass issued, cancelled ones included. DEMO: in memory only, so it's forgotten on relaunch.
    var sponsorships: [SponsorshipRecord] = []

    /// - Parameters:
    ///   - latency: simulated round-trip time; keep `.zero` in tests.
    ///   - clock: what `latency` sleeps on — inject a test clock to control it.
    ///   - now: the current date, for filtering out past events.
    public init<C: Clock>(
        seed: MockSeed = .demo,
        latency: Duration = .zero,
        clock: C = ContinuousClock(),
        now: @escaping @Sendable () -> Date = Date.init
    ) where C.Duration == Duration {
        self.sleep = { try await clock.sleep(for: $0) }
        self.now = now
        self.latency = latency
        members = Dictionary(uniqueKeysWithValues: seed.members.map { ($0.id, $0) })
        phones = seed.phones
        passes = seed.passes
        guardPins = seed.guardPins
        consentPolicy = seed.consentPolicy
        events = seed.events
        announcements = seed.announcements
        for passId in seed.revokedPassIds {
            revocationCursor += 1
            revocations.append((revocationCursor, passId))
        }
    }

    /// A `URLSession` whose requests this server answers. The server is captured weakly,
    /// so a session outliving its server fails with `cannotConnectToHost` instead of leaking it.
    public nonisolated func makeSession() -> URLSession {
        MockURLProtocol.makeSession { [weak self] request in
            guard let self else { throw URLError(.cannotConnectToHost) }
            return try await self.handle(request)
        }
    }

    // MARK: - Demo & test knobs

    public func setLatency(_ latency: Duration) {
        self.latency = latency
    }

    /// While offline every request fails with `URLError(.notConnectedToInternet)`.
    public func setOffline(_ isOffline: Bool) {
        self.isOffline = isOffline
    }

    /// The next `count` requests fail with `status`, regardless of route.
    public func failNext(_ count: Int, status: Int) {
        injectedFailures = count > 0 ? (count, status) : nil
    }

    /// Every outstanding access token starts getting 401; refresh tokens keep working.
    public func expireAccessTokens() {
        accessEpoch += 1
    }

    public func revoke(passId: UUID) {
        revocationCursor += 1
        revocations.append((revocationCursor, passId))
    }

    /// Publishes a new version of the same consent text, so every member has to agree again.
    public func bumpConsentPolicyVersion() {
        consentPolicy = ConsentPolicy(version: consentPolicy.version + 1, items: consentPolicy.items)
    }

    /// Everything uploaded so far, oldest first — lets demos and tests see what reached the server.
    public var storedScanEvents: [ScanEvent] {
        scanEvents.values.sorted { $0.scannedAt < $1.scannedAt }
    }

    // MARK: - Handling

    public func handle(_ request: MockRequest) async throws(URLError) -> MockResponse {
        if latency > .zero {
            try? await sleep(latency)
        }
        if isOffline {
            throw URLError(.notConnectedToInternet)
        }
        if let failure = injectedFailures {
            injectedFailures = failure.remaining > 1 ? (failure.remaining - 1, failure.status) : nil
            return .error(status: failure.status, code: "injected_failure", message: "Failure injected by the demo.")
        }
        return route(request)
    }
}

/// A guest pass as the server keeps it: who sponsored it and whether it was cancelled.
struct SponsorshipRecord {
    let sponsorship: Sponsorship
    let sponsorId: UUID
    var isCancelled = false
}
