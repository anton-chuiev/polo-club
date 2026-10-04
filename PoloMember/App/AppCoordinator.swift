import Foundation
import Observation
import PoloData
import PoloDomain
import PoloSecurity

/// Owns the top-level route and builds each screen's view model with its dependencies.
@Observable
final class AppCoordinator {
    enum Route: Hashable {
        case signIn
        case consent
        case home
    }

    private(set) var route: Route
    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
        if container.restoredSession == nil {
            route = .signIn
        } else {
            // A cached consent opens the app offline; `routeDidChange` re-checks its version once online.
            route = (try? container.consentCache.load()) == nil ? .consent : .home
        }
    }

    func makeSignInViewModel() -> SignInViewModel {
        let api = container.api
        return SignInViewModel(
            requestCode: { phone throws(APIError) in
                try await api.send(PoloAPI.requestOTP(phone: phone))
            },
            verifyCode: { phone, code throws(APIError) in
                try await api.send(PoloAPI.verifyOTP(phone: phone, code: code))
            },
            onSignedIn: { [weak self] session in
                await self?.didSignIn(session)
            }
        )
    }

    func makeConsentViewModel() -> ConsentViewModel {
        let consent = container.consent
        return ConsentViewModel(
            load: { () throws(APIError) in
                (try await consent.policy(), try await consent.record())
            },
            accept: { purposes, version throws(APIError) in
                try await consent.accept(purposes, version: version)
            },
            onAccepted: { [weak self] record in
                self?.didAcceptConsent(record)
            },
            onUnauthorized: { [weak self] in
                await self?.signOut()
            }
        )
    }

    func makePassViewModel() -> PassViewModel {
        let passes = container.passes
        return PassViewModel(
            cached: passes.cachedPass(),
            refresh: { () throws(PassError) in try await passes.refresh() },
            // A missing device key means no code; the next refresh creates a key and re-binds the credential.
            makeCode: { credential, date in try? passes.presenter().qrPayload(for: credential, at: date) },
            wallet: container.wallet,
            onUnauthorized: { [weak self] in await self?.signOut() }
        )
    }

    func makeScheduleViewModel() -> ScheduleViewModel {
        let events = container.events
        return ScheduleViewModel(
            cached: events.cachedEvents(),
            refresh: { () throws(APIError) in try await events.refresh() },
            calendarService: container.calendar,
            onUnauthorized: { [weak self] in await self?.signOut() }
        )
    }

    func routeDidChange() async {
        guard route == .home else { return }
        await revalidateConsent()
    }

    func signOut() async {
        await container.auth.end()
        // `AuthSession` already cleared the session item through its change handler; this covers a session it never held.
        try? container.sessionStore.delete()
        try? container.consentCache.delete()
        container.passes.clear()
        container.wallet.removeAll()
        container.events.clear()
        container.calendar.removeAll()
        route = .signIn
    }

    #if DEBUG
    /// Demo: the club publishes a new policy version, so the member has to agree again.
    func publishNewConsentPolicy() async {
        await container.bumpConsentPolicyVersion()
        await revalidateConsent()
    }

    /// Demo: the club revokes the member's pass, e.g. after a reported lost phone.
    func revokePass(_ passId: UUID) async {
        await container.revokePass(passId)
    }
    #endif

    private func didSignIn(_ session: MemberSession) async {
        // Best effort: if the Keychain write fails the member stays signed in until the app is closed.
        try? container.sessionStore.save(session)
        await container.auth.start(session.tokens)
        // The consent screen skips itself when the server already has a current record (a new device).
        route = .consent
    }

    private func didAcceptConsent(_ record: ConsentRecord) {
        // Best effort: without the cache the next launch just checks consent with the server again.
        try? container.consentCache.save(record)
        route = .home
    }

    /// Offline or a server error keeps the cached consent; it's checked again on the next launch.
    private func revalidateConsent() async {
        guard let policy = try? await container.consent.policy() else { return }
        let cached = try? container.consentCache.load()
        if !policy.isSatisfied(by: cached) {
            route = .consent
        }
    }
}
