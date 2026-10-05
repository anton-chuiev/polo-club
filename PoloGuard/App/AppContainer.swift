import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import PoloSecurity

/// Composition root: builds the object graph once per launch.
final class AppContainer {
    let api: any APIClient
    let auth: AuthSession
    let store: PoloStore
    let sync: SyncEngine
    let gate: GateDecision
    let sessionStore: any SecureValueStore<GuardSession>
    /// The session saved by an earlier launch — lets a guard keep scanning offline after a restart.
    let restoredSession: GuardSession?
    #if DEBUG
    let demoScans = DemoScanGenerator()
    #endif

    /// The demo backend. Sessions hold it weakly, so the container keeps it alive.
    private let server = MockServer(latency: AppContainer.serverLatency)

    init() throws {
        #if DEBUG
        if UITestLaunch.isActive {
            UITestLaunch.eraseAppData()
        }
        #endif
        let sessionStore = KeychainValueStore<GuardSession>(
            service: "com.antonchuiev.poloclub.pologuard",
            account: "guard-session"
        )
        // An unreadable item is treated as signed out; the guard simply signs in again.
        let restoredSession = try? sessionStore.load()
        let auth = AuthSession(tokens: restoredSession?.tokens) { tokens in
            Self.persist(tokens, in: sessionStore)
        }
        // A literal URL: it can't fail to parse.
        let baseURL = URL(string: "https://api.poloclub.test")!
        let api = HTTPAPIClient(session: server.makeSession(), baseURL: baseURL, auth: auth)
        let store = try PoloStore()

        self.sessionStore = sessionStore
        self.restoredSession = restoredSession
        self.auth = auth
        self.api = api
        self.store = store
        sync = SyncEngine(api: api, store: store)
        gate = GateDecision(
            verifier: PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey),
            revocations: store.revocations,
            scanLog: store.scanLog
        )
    }

    #if DEBUG
    var isServerOffline: Bool {
        get async { await server.isOffline }
    }

    func setServerOffline(_ isOffline: Bool) async {
        await server.setOffline(isOffline)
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
    /// Sign-in saves the full session (with its gate) first; here only the tokens change.
    private nonisolated static func persist(_ tokens: AuthTokens?, in store: KeychainValueStore<GuardSession>) {
        guard let tokens else {
            try? store.delete()
            return
        }
        guard let current = try? store.load() else { return }
        try? store.save(GuardSession(tokens: tokens, gateId: current.gateId))
    }
}
