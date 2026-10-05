import Foundation
import PoloData
import PoloDomain
import PoloMockServer

/// Composition root: builds the object graph once per launch.
final class AppContainer {
    let api: any APIClient
    let auth: AuthSession
    let consent: ConsentRepository
    let account: AccountRepository
    /// The data export waiting to be shared — personal data, removed when the privacy screen closes and on sign-out.
    let dataExport = DataExportFile.standard
    let passes: PassRepository
    let sponsorships: SponsorshipRepository
    let events: EventRepository
    let announcements: AnnouncementRepository
    /// Ended on sign-out, so a refresh still in flight can't write the old session's data back into a cache.
    let sessionFence: SessionFence
    let readAnnouncements = AnnouncementReadStore()
    let notificationPermission = NotificationPermission(authorizer: SystemNotificationAuthorizer())
    let wallet: any WalletService
    let calendar: any CalendarService
    let sessionStore: any SecureValueStore<MemberSession>
    /// The last consent the member agreed to — lets the app open offline after a restart.
    let consentCache: any SecureValueStore<ConsentRecord>
    /// The session saved by an earlier launch.
    let restoredSession: MemberSession?

    /// The demo backend. Sessions hold it weakly, so the container keeps it alive.
    private let server = MockServer(latency: AppContainer.serverLatency)

    init() {
        #if DEBUG
        if UITestLaunch.isActive {
            UITestLaunch.eraseAppData()
        }
        #endif
        let service = "com.antonchuiev.poloclub.polomember"
        let sessionStore = KeychainValueStore<MemberSession>(service: service, account: "member-session")
        // An unreadable item is treated as signed out; the member simply signs in again.
        let restoredSession = try? sessionStore.load()
        let auth = AuthSession(tokens: restoredSession?.tokens) { tokens in
            Self.persist(tokens, in: sessionStore)
        }
        // A literal URL: it can't fail to parse.
        let baseURL = URL(string: "https://api.poloclub.test")!
        let api = HTTPAPIClient(session: server.makeSession(), baseURL: baseURL, auth: auth)
        let sessionFence = SessionFence()

        self.sessionStore = sessionStore
        self.restoredSession = restoredSession
        self.auth = auth
        self.api = api
        self.sessionFence = sessionFence
        consent = ConsentRepository(api: api)
        account = AccountRepository(api: api)
        consentCache = KeychainValueStore<ConsentRecord>(service: service, account: "consent")
        // One key binds the member's pass and the guest passes they sponsor.
        let deviceKey = DeviceKey(store: KeychainValueStore<Data>(service: service, account: "device-key"))
        passes = PassRepository(
            api: api,
            deviceKey: deviceKey,
            cache: KeychainValueStore<PassRepository.CacheEntry>(service: service, account: "pass"),
            fence: sessionFence
        )
        // Guest names are personal data: the Keychain, like the member's pass.
        sponsorships = SponsorshipRepository(
            api: api,
            deviceKey: deviceKey,
            cache: KeychainValueStore<SponsorshipRepository.CacheEntry>(service: service, account: "guests"),
            fence: sessionFence
        )
        // Neither is personal data, so plain files rather than the Keychain.
        events = EventRepository(
            api: api, cache: FileValueStore<[ClubEvent]>.applicationSupport(named: "events.json"), fence: sessionFence
        )
        announcements = AnnouncementRepository(
            api: api, cache: FileValueStore<[Announcement]>.applicationSupport(named: "announcements.json"),
            fence: sessionFence
        )
        wallet = MockWalletService()
        calendar = EventKitCalendarService()
    }

    #if DEBUG
    func bumpConsentPolicyVersion() async {
        await server.bumpConsentPolicyVersion()
    }

    func revokePass(_ passId: UUID) async {
        await server.revoke(passId: passId)
    }
    #endif

    /// Simulated round trip, so loading states are visible in the demo; UI tests skip it.
    private static var serverLatency: Duration {
        #if DEBUG
        if UITestLaunch.isActive { return .zero }
        #endif
        return .milliseconds(300)
    }

    /// Keeps the Keychain copy in step with `AuthSession`, including token pairs rotated by a refresh.
    /// Sign-in saves the full session (with the member id) first; here only the tokens change.
    private nonisolated static func persist(_ tokens: AuthTokens?, in store: KeychainValueStore<MemberSession>) {
        guard let tokens else {
            try? store.delete()
            return
        }
        guard let current = try? store.load() else { return }
        try? store.save(MemberSession(tokens: tokens, memberId: current.memberId))
    }
}
