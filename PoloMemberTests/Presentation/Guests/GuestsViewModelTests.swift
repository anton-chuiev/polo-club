import Foundation
import PoloData
import PoloDomain
import PoloSecurity
import Testing
@testable import PoloMember

@MainActor
struct GuestsViewModelTests {
    /// Saturday 3 Oct 2026, 12:00:15 at the club (UTC+2) — mid rotation window.
    static let now = clubDate("2026-10-03T12:00:15")

    static func guest(_ name: String, visit day: String, credentialByte: UInt8 = 1) -> GuestPass {
        let start = clubDate("\(day)T00:00:00")
        let pass = Pass(
            id: UUID(), memberId: UUID(), kind: .guest(sponsorId: UUID()),
            validFrom: start, validUntil: start.addingTimeInterval(86_400)
        )
        return GuestPass(
            sponsorship: Sponsorship(id: UUID(), guestName: name, pass: pass),
            credential: SignedCredential(payload: Data([credentialByte]), signature: Data([0]))
        )
    }

    static let past = guest("Past Guest", visit: "2026-10-01")
    static let today = guest("Today Guest", visit: "2026-10-03", credentialByte: 2)
    static let upcoming = guest("Upcoming Guest", visit: "2026-10-12", credentialByte: 3)
    static let list = GuestList(policy: .club, guests: [upcoming, past, today])

    func makeViewModel(
        cached: GuestList? = Self.list,
        refresh: @escaping GuestsViewModel.Refresh = { () throws(SponsorshipError) in Self.list },
        sponsor: @escaping GuestsViewModel.Sponsor = { _, _ throws(SponsorshipError) in Self.list },
        cancel: @escaping GuestsViewModel.Cancel = { _ throws(SponsorshipError) in Self.list },
        makeCode: @escaping GuestsViewModel.MakeCode = { _, _ in "PC1.code" },
        onUnauthorized: @escaping () async -> Void = {}
    ) -> GuestsViewModel {
        GuestsViewModel(
            cached: cached, refresh: refresh, sponsor: sponsor, cancel: cancel, makeCode: makeCode,
            now: { Self.now }, onUnauthorized: onUnauthorized
        )
    }

    // MARK: - List

    @Test("Cached guests show immediately, soonest visit first, with this month's allowance")
    func showsCachedGuests() {
        let viewModel = makeViewModel()

        #expect(viewModel.guests.map(\.sponsorship.guestName) == ["Past Guest", "Today Guest", "Upcoming Guest"])
        #expect(viewModel.allowance?.used == 3)
        #expect(viewModel.allowance?.limit == 4)
        #expect(viewModel.allowanceTitle?.hasPrefix("3 of 4 guest passes used in ") == true)
    }

    @Test("Each guest's status follows the club day of the visit")
    func statuses() {
        let viewModel = makeViewModel()

        #expect(viewModel.status(of: Self.past) == .past)
        #expect(viewModel.status(of: Self.today) == .today)
        #expect(viewModel.status(of: Self.upcoming) == .upcoming)
    }

    @Test("Only an upcoming guest can be cancelled")
    func canCancelOnlyUpcoming() {
        let viewModel = makeViewModel()

        #expect(viewModel.canCancel(Self.upcoming))
        #expect(!viewModel.canCancel(Self.today))
        #expect(!viewModel.canCancel(Self.past))
    }

    @Test("Without a cache the guests load, then show")
    func loadsWithoutCache() async {
        let viewModel = makeViewModel(cached: nil)
        #expect(viewModel.phase == .loading)
        #expect(viewModel.allowance == nil)

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(Self.list))
    }

    @Test("Offline, the cached guests stay and the offline notice shows")
    func offlineKeepsCache() async {
        let viewModel = makeViewModel(refresh: { () throws(SponsorshipError) in throw .api(.offline) })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(Self.list))
        #expect(viewModel.isOffline)
    }

    @Test("Without a cache, a failed load says why", arguments: [
        (SponsorshipError.api(.offline), GuestsLoadError.offline),
        (.api(.server(status: 500, code: nil)), .unavailable),
        (.invalidCredential, .unavailable),
    ])
    func failedLoad(error: SponsorshipError, expected: GuestsLoadError) async {
        let viewModel = makeViewModel(cached: nil, refresh: { () throws(SponsorshipError) in throw error })

        await viewModel.refresh()

        #expect(viewModel.phase == .failed(expected))
    }

    @Test("An expired session signs the member out")
    func unauthorizedSignsOut() async {
        var signedOut = false
        let viewModel = makeViewModel(
            refresh: { () throws(SponsorshipError) in throw .api(.unauthorized) },
            onUnauthorized: { signedOut = true }
        )

        await viewModel.refresh()

        #expect(signedOut)
    }

    @Test("A cancelled refresh changes nothing")
    func cancelledRefresh() async {
        let viewModel = makeViewModel(cached: nil, refresh: { () throws(SponsorshipError) in throw .api(.cancelled) })

        await viewModel.refresh()

        #expect(viewModel.phase == .loading)
    }

    // MARK: - Sponsor form

    @Test("Starting a sponsorship opens an empty form on today")
    func startResetsForm() {
        let viewModel = makeViewModel()
        viewModel.guestName = "Old"
        viewModel.visitDate = clubDate("2026-10-20T00:00:00")

        viewModel.startSponsoring()

        #expect(viewModel.isSponsorFormShown)
        #expect(viewModel.guestName.isEmpty)
        #expect(viewModel.visitDate == clubDate("2026-10-03T00:00:00"))
        #expect(viewModel.formError == nil)
    }

    @Test("Visits can be picked from today up to the booking horizon")
    func bookableDays() {
        let viewModel = makeViewModel()

        #expect(viewModel.bookableDays == clubDate("2026-10-03T00:00:00")...clubDate("2026-12-02T00:00:00"))
    }

    @Test("The form needs a name of sensible length and a bookable day", arguments: [
        ("Lerato Dube", "2026-10-20", true),
        ("   ", "2026-10-20", false),
        (String(repeating: "a", count: 81), "2026-10-20", false),
        ("Lerato Dube", "2026-10-02", false),
        ("Lerato Dube", "2026-12-03", false),
    ])
    func canSubmit(name: String, day: String, expected: Bool) {
        let viewModel = makeViewModel(cached: GuestList(policy: .club, guests: []))
        viewModel.guestName = name
        viewModel.visitDate = clubDate("\(day)T00:00:00")

        #expect(viewModel.canSubmit == expected)
    }

    @Test("A month with no guest passes left is explained before submitting; another month is fine")
    func monthFullHint() {
        let full = GuestList(policy: .club, guests: [Self.past, Self.today, Self.upcoming, Self.guest("Fourth", visit: "2026-10-30")])
        let viewModel = makeViewModel(cached: full)
        viewModel.guestName = "Lerato Dube"

        viewModel.visitDate = clubDate("2026-10-20T00:00:00")
        #expect(viewModel.formHint != nil)
        #expect(!viewModel.canSubmit)

        viewModel.visitDate = clubDate("2026-11-02T00:00:00")
        #expect(viewModel.formHint == nil)
        #expect(viewModel.canSubmit)
    }

    @Test("Submitting sends the trimmed name and the picked day, shows the new list and closes the form")
    func submitSucceeds() async {
        let created = Self.guest("Lerato Dube", visit: "2026-10-20")
        let updated = GuestList(policy: .club, guests: [created])
        var sent: (name: String, date: Date)?
        let viewModel = makeViewModel(sponsor: { name, date throws(SponsorshipError) in
            sent = (name, date)
            return updated
        })
        viewModel.startSponsoring()
        viewModel.guestName = "  Lerato Dube "
        viewModel.visitDate = clubDate("2026-10-20T00:00:00")

        await viewModel.submit()

        #expect(sent?.name == "Lerato Dube")
        #expect(sent?.date == clubDate("2026-10-20T00:00:00"))
        #expect(viewModel.phase == .ready(updated))
        #expect(!viewModel.isSponsorFormShown)
    }

    @Test("A refused or failed submit keeps the form open and says why", arguments: [
        (SponsorshipError.limitReached, "No guest passes left"),
        (.invalidVisitDate, "from today up to two months ahead"),
        (.invalidGuestName, "full name"),
        (.api(.offline), "offline"),
        (.api(.server(status: 500, code: nil)), "couldn't be created"),
    ])
    func submitFails(error: SponsorshipError, message: String) async {
        let viewModel = makeViewModel(sponsor: { _, _ throws(SponsorshipError) in throw error })
        viewModel.startSponsoring()
        viewModel.guestName = "Lerato Dube"
        viewModel.visitDate = clubDate("2026-11-02T00:00:00")

        await viewModel.submit()

        #expect(viewModel.isSponsorFormShown)
        #expect(viewModel.formError?.contains(message) == true)
        #expect(viewModel.phase == .ready(Self.list))
    }

    @Test("An invalid form isn't sent")
    func invalidFormNotSent() async {
        var sent = false
        let viewModel = makeViewModel(sponsor: { _, _ throws(SponsorshipError) in
            sent = true
            return Self.list
        })
        viewModel.startSponsoring()

        await viewModel.submit()

        #expect(!sent)
    }

    // MARK: - Cancel

    @Test("Cancelling a guest shows the list without them")
    func cancelSucceeds() async {
        let remaining = GuestList(policy: .club, guests: [Self.past, Self.today])
        var cancelledId: UUID?
        let viewModel = makeViewModel(cancel: { id throws(SponsorshipError) in
            cancelledId = id
            return remaining
        })

        let isGone = await viewModel.cancel(Self.upcoming)

        #expect(isGone)
        #expect(cancelledId == Self.upcoming.id)
        #expect(viewModel.phase == .ready(remaining))
        #expect(viewModel.cancellingId == nil)
    }

    @Test("A failed cancel keeps the guest and says why", arguments: [
        (SponsorshipError.tooLateToCancel, "visit day has started"),
        (.api(.offline), "offline"),
        (.api(.server(status: 500, code: nil)), "couldn't be cancelled"),
    ])
    func cancelFails(error: SponsorshipError, message: String) async {
        let viewModel = makeViewModel(cancel: { _ throws(SponsorshipError) in throw error })

        let isGone = await viewModel.cancel(Self.upcoming)

        #expect(!isGone)
        #expect(viewModel.cancelError?.contains(message) == true)
        #expect(viewModel.phase == .ready(Self.list))
    }

    @Test("Dismissing the cancel alert forgets the error")
    func dismissCancelError() async {
        let viewModel = makeViewModel(cancel: { _ throws(SponsorshipError) in throw .tooLateToCancel })
        await viewModel.cancel(Self.upcoming)
        #expect(viewModel.isShowingCancelError)

        viewModel.isShowingCancelError = false

        #expect(viewModel.cancelError == nil)
    }

    // MARK: - Guest QR

    @Test("Only a guest whose visit is today gets a code")
    func codeOnlyOnVisitDay() {
        var signed: [SignedCredential] = []
        let viewModel = makeViewModel(makeCode: { credential, _ in
            signed.append(credential)
            return "PC1.code"
        })

        #expect(viewModel.qrImage(for: Self.upcoming, at: Self.now) == nil)
        #expect(viewModel.qrImage(for: Self.past, at: Self.now) == nil)
        #expect(viewModel.qrImage(for: Self.today, at: Self.now) != nil)
        #expect(signed == [Self.today.credential])
    }

    @Test("The code is signed once per rotation window and again in the next one")
    func codeRotatesPerWindow() {
        var signedAt: [Date] = []
        let viewModel = makeViewModel(makeCode: { _, date in
            signedAt.append(date)
            return "PC1.code"
        })

        _ = viewModel.qrImage(for: Self.today, at: Self.now)
        _ = viewModel.qrImage(for: Self.today, at: Self.now.addingTimeInterval(5))
        _ = viewModel.qrImage(for: Self.today, at: Self.now.addingTimeInterval(30))

        #expect(signedAt == [Self.now, Self.now.addingTimeInterval(30)])
    }
}

/// A wall-clock time at the club (UTC+2, no daylight saving), as `yyyy-MM-ddTHH:mm:ss`.
private func clubDate(_ local: String) -> Date {
    // A fixed-format literal from the tests; it always parses.
    try! Date("\(local)+02:00", strategy: .iso8601)
}
