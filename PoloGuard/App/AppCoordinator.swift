import Foundation
import Observation
import PoloData
#if DEBUG
import PoloMockServer
#endif

/// Owns the top-level route and builds each screen's view model with its dependencies.
@Observable
final class AppCoordinator {
    enum Route: Hashable {
        case signIn
        case gate(gateId: String)
    }

    private(set) var route: Route
    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
        route = container.restoredSession.map { .gate(gateId: $0.gateId) } ?? .signIn
    }

    #if DEBUG
    var demoScans: DemoScanGenerator { container.demoScans }
    #endif

    func makeSignInViewModel() -> SignInViewModel {
        let api = container.api
        return SignInViewModel(
            authenticate: { gateId, pin throws(APIError) in
                try await api.send(PoloAPI.guardSession(gateId: gateId, pin: pin))
            },
            onSignedIn: { [weak self] session in
                await self?.didSignIn(session)
            }
        )
    }

    func makeGateViewModel(gateId: String) -> GateViewModel {
        let sync = container.sync
        return GateViewModel(
            gateId: gateId,
            verifier: container.verifier,
            revocations: container.store.revocations,
            scanLog: container.store.scanLog,
            sync: { await sync.syncNow() },
            onUnauthorized: { [weak self] in
                await self?.signOut()
            }
        )
    }

    /// The periodic sync runs only while a guard is signed in at a gate.
    func routeDidChange() async {
        switch route {
        case .gate: await container.sync.start()
        case .signIn: await container.sync.stop()
        }
    }

    func signOut() async {
        await container.auth.end()
        // `AuthSession` already cleared the Keychain through its change handler; this covers a session it never held.
        try? container.sessionStore.delete()
        route = .signIn
    }

    private func didSignIn(_ session: GuardSession) async {
        // Best effort: if the Keychain write fails the guard can still scan, just not across a relaunch.
        try? container.sessionStore.save(session)
        await container.auth.start(session.tokens)
        route = .gate(gateId: session.gateId)
    }
}
