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
    /// Tab selection and the Updates stack; holds a deep link until Home is on screen.
    let router = HomeRouter()
    private let container: AppContainer
    /// One per signed-in session: notifications refresh it and the tab badge reads it.
    @ObservationIgnored private var updates: UpdatesViewModel?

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

    func makeGuestsViewModel() -> GuestsViewModel {
        let sponsorships = container.sponsorships
        return GuestsViewModel(
            cached: sponsorships.cachedGuests(),
            refresh: { () throws(SponsorshipError) in try await sponsorships.refresh() },
            sponsor: { name, date throws(SponsorshipError) in try await sponsorships.sponsor(guestName: name, visitDate: date) },
            cancel: { id throws(SponsorshipError) in try await sponsorships.cancel(id) },
            // Same key as the member's pass; a missing one means no code until the next refresh re-binds the credentials.
            makeCode: { credential, date in try? sponsorships.presenter().qrPayload(for: credential, at: date) },
            onUnauthorized: { [weak self] in await self?.signOut() }
        )
    }

    func makePrivacyViewModel() -> PrivacyViewModel {
        let consent = container.consent
        let account = container.account
        let dataExport = container.dataExport
        let cached = try? container.consentCache.load()
        return PrivacyViewModel(
            // DEMO: the in-memory server forgets consents on relaunch, so the cached one stands in for a missing record.
            load: { () throws(APIError) in (try await consent.policy(), try await consent.record() ?? cached) },
            accept: { purposes, version throws(APIError) in try await consent.accept(purposes, version: version) },
            exportData: { () throws(APIError) in try await account.exportData() },
            writeExport: { try dataExport.write($0, exportedAt: Date()) },
            removeExport: { dataExport.removeAll() },
            deleteAccount: { () throws(APIError) in try await account.deleteAccount() },
            onConsentChanged: { [weak self] record in await self?.consentDidChange(record) },
            onAccessWithdrawn: { [weak self] in self?.accessDidWithdraw() },
            onAccountDeleted: { [weak self] in await self?.signOut() },
            onPolicyChanged: { [weak self] in self?.privacyFoundNewPolicy() },
            onUnauthorized: { [weak self] in await self?.signOut() }
        )
    }

    /// Foreground banners follow the `clubUpdates` consent; iOS shows background ones on its own.
    var allowsClubNotifications: Bool {
        NotificationPermission.allowsClubUpdates(try? container.consentCache.load())
    }

    /// The Updates feed for this session, created on first use.
    func updatesViewModel() -> UpdatesViewModel {
        if let updates { return updates }
        let announcements = container.announcements
        let events = container.events
        let viewModel = UpdatesViewModel(
            cached: announcements.cachedAnnouncements(),
            refresh: { () throws(APIError) in try await announcements.refresh() },
            cachedEvents: { events.cachedEvents() },
            readStore: container.readAnnouncements,
            calendarService: container.calendar,
            onUnauthorized: { [weak self] in await self?.signOut() }
        )
        updates = viewModel
        return viewModel
    }

    func routeDidChange() async {
        guard route == .home else {
            router.homeDidDisappear()
            return
        }
        router.homeDidAppear()
        await container.notificationPermission.requestIfConsented(try? container.consentCache.load())
        await revalidateConsent()
    }

    /// A `poloclub://` URL or a notification tap. Before Home is on screen the link waits in the router.
    func handle(_ link: DeepLink) {
        router.handle(link)
    }

    /// A notification arrived while the app is open: fetch the announcement it's likely about.
    /// Not awaited, so the banner isn't held up by the request.
    func notificationArrived() {
        guard route == .home, let updates else { return }
        Task { await updates.refresh() }
    }

    func signOut() async {
        // First: a refresh whose answer arrives from here on can't cache it, so the clears below are final.
        container.sessionFence.endSession()
        await container.auth.end()
        // `AuthSession` already cleared the session item through its change handler; this covers a session it never held.
        try? container.sessionStore.delete()
        try? container.consentCache.delete()
        container.passes.clear()
        container.sponsorships.clear()
        container.wallet.removeAll()
        container.events.clear()
        container.calendar.removeAll()
        container.announcements.clear()
        container.readAnnouncements.removeAll()
        container.dataExport.removeAll()
        // The previous member's club news stays off the lock screen.
        container.notificationPermission.consentDidChange(nil)
        updates = nil
        router.reset()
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

    /// Granting `clubUpdates` asks for the notification permission; withdrawing it clears delivered club news.
    private func consentDidChange(_ record: ConsentRecord) async {
        try? container.consentCache.save(record)
        container.notificationPermission.consentDidChange(record)
        await container.notificationPermission.requestIfConsented(record)
    }

    /// The server has revoked the pass and upcoming guest passes; the device forgets them and the member is back at
    /// the consent screen, where they can agree again or sign out.
    private func accessDidWithdraw() {
        // First, as on sign-out: a refresh in flight can't write the revoked pass or guests back.
        container.sessionFence.endSession()
        // No accepted consent remains, so the next launch opens the consent screen too.
        try? container.consentCache.delete()
        container.passes.clear()
        container.sponsorships.clear()
        container.wallet.removeAll()
        router.isPrivacyPresented = false
        route = .consent
    }

    /// The privacy screen met a newer policy (or no current record): the member reviews it on the consent screen.
    private func privacyFoundNewPolicy() {
        router.isPrivacyPresented = false
        route = .consent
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
