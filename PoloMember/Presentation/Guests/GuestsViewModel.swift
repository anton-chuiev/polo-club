import CoreGraphics
import Foundation
import Observation
import PoloData
import PoloDomain
import PoloSecurity

/// The member's sponsored guests: the month's allowance, the guest list (cached, so a guest's QR works offline),
/// sponsoring a new guest and cancelling an upcoming one.
@Observable
final class GuestsViewModel {
    enum Phase: Equatable {
        case loading
        case ready(GuestList)
        case failed(GuestsLoadError)
    }

    typealias Refresh = () async throws(SponsorshipError) -> GuestList
    typealias Sponsor = (_ guestName: String, _ visitDate: Date) async throws(SponsorshipError) -> GuestList
    typealias Cancel = (_ sponsorshipId: UUID) async throws(SponsorshipError) -> GuestList
    /// Signs `credential` for the window containing the date; `nil` when this device can't sign.
    typealias MakeCode = (_ credential: SignedCredential, _ date: Date) -> String?

    private(set) var phase: Phase
    /// The last refresh couldn't reach the club; the cached guests are shown and their passes still work.
    private(set) var isOffline = false
    private(set) var isRefreshing = false

    /// The "Sponsor a guest" sheet.
    var isSponsorFormShown = false
    var guestName = ""
    var visitDate: Date
    private(set) var isSubmitting = false
    private(set) var formError: String?

    private(set) var cancellingId: UUID?
    /// Why the last cancel failed; shown as an alert.
    private(set) var cancelError: String?

    /// Drives the alert; dismissing it forgets the error.
    var isShowingCancelError: Bool {
        get { cancelError != nil }
        set { if !newValue { cancelError = nil } }
    }

    let calendar = Calendar.club
    private let refreshGuests: Refresh
    private let sponsorGuest: Sponsor
    private let cancelGuest: Cancel
    private let makeCode: MakeCode
    private let window: RotationWindow
    private let now: () -> Date
    private let onUnauthorized: () async -> Void
    private let qrGenerator = QRCodeGenerator()

    /// One code per window and credential: re-rendering every second must not re-sign or re-render the QR.
    @ObservationIgnored private var currentCode: (window: UInt64, credential: SignedCredential, image: CGImage?)?

    init(
        cached: GuestList?,
        refresh: @escaping Refresh,
        sponsor: @escaping Sponsor,
        cancel: @escaping Cancel,
        makeCode: @escaping MakeCode,
        window: RotationWindow = RotationWindow(),
        now: @escaping () -> Date = Date.init,
        onUnauthorized: @escaping () async -> Void
    ) {
        phase = cached.map(Phase.ready) ?? .loading
        refreshGuests = refresh
        sponsorGuest = sponsor
        cancelGuest = cancel
        self.makeCode = makeCode
        self.window = window
        self.now = now
        self.onUnauthorized = onUnauthorized
        visitDate = Calendar.club.startOfDay(for: now())
    }

    // MARK: - List

    var guests: [GuestPass] {
        guard case .ready(let list) = phase else { return [] }
        return list.guests
    }

    func guest(id: UUID) -> GuestPass? {
        guests.first { $0.id == id }
    }

    /// This month's allowance, e.g. (2, 4); `nil` until the club's rules are known.
    var allowance: (used: Int, limit: Int)? {
        guard case .ready(let list) = phase else { return nil }
        return (list.policy.used(by: list.sponsorships, inMonthOf: now(), calendar: calendar), list.policy.monthlyLimit)
    }

    var allowanceTitle: String? {
        allowance.map { "\($0.used) of \($0.limit) guest passes used in \(monthName(of: now()))" }
    }

    func status(of guest: GuestPass) -> Sponsorship.Status {
        guest.sponsorship.status(at: now())
    }

    func canCancel(_ guest: GuestPass) -> Bool {
        guard case .ready(let list) = phase else { return false }
        return list.policy.canCancel(guest.sponsorship, now: now())
    }

    /// Offline or a server error keeps the cached guests on screen.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if case .failed = phase {
            phase = .loading
        }
        do {
            phase = .ready(try await refreshGuests())
            isOffline = false
        } catch .api(.cancelled) {
            return
        } catch .api(.unauthorized) {
            await onUnauthorized()
        } catch {
            let failure = GuestsLoadError(error)
            if case .ready = phase {
                isOffline = failure == .offline
            } else {
                phase = .failed(failure)
            }
        }
    }

    // MARK: - Sponsor

    /// The visit days the date picker offers; `nil` until the club's rules are known.
    var bookableDays: ClosedRange<Date>? {
        guard case .ready(let list) = phase else { return nil }
        return list.policy.bookableDays(from: now(), calendar: calendar)
    }

    /// Why the picked month can't take another guest, before the member submits.
    var formHint: String? {
        guard case .ready(let list) = phase,
              list.policy.remaining(after: list.sponsorships, inMonthOf: visitDate, calendar: calendar) == 0
        else { return nil }
        return "No guest passes left for \(monthName(of: visitDate)). Pick a date in another month."
    }

    var canSubmit: Bool {
        guard case .ready(let list) = phase, !isSubmitting, formHint == nil else { return false }
        let name = trimmedName
        return !name.isEmpty
            && name.count <= Sponsorship.maxGuestNameLength
            && list.policy.isBookable(visitDate, now: now(), calendar: calendar)
    }

    func startSponsoring() {
        guestName = ""
        visitDate = calendar.startOfDay(for: now())
        formError = nil
        isSponsorFormShown = true
    }

    func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        formError = nil
        do {
            phase = .ready(try await sponsorGuest(trimmedName, visitDate))
            isSponsorFormShown = false
        } catch .api(.cancelled) {
            return
        } catch .api(.unauthorized) {
            await onUnauthorized()
        } catch {
            formError = message(for: error)
        }
    }

    // MARK: - Cancel

    /// Returns whether the guest is gone, so the guest's screen can close.
    @discardableResult
    func cancel(_ guest: GuestPass) async -> Bool {
        guard cancellingId == nil else { return false }
        cancellingId = guest.id
        defer { cancellingId = nil }
        do {
            phase = .ready(try await cancelGuest(guest.id))
            return true
        } catch .api(.cancelled) {
            return false
        } catch .api(.unauthorized) {
            await onUnauthorized()
            return false
        } catch .tooLateToCancel {
            cancelError = "The visit day has started, so this guest pass can't be cancelled."
            return false
        } catch .api(.offline) {
            cancelError = "You're offline. Cancelling a guest pass needs a connection."
            return false
        } catch {
            cancelError = "The guest pass couldn't be cancelled. Try again in a moment."
            return false
        }
    }

    // MARK: - Guest QR

    /// The rotating code for the window containing `date`; `nil` unless it's the visit day.
    func qrImage(for guest: GuestPass, at date: Date) -> CGImage? {
        guard guest.sponsorship.status(at: date) == .today else { return nil }
        let index = window.index(at: date)
        if let currentCode, currentCode.window == index, currentCode.credential == guest.credential {
            return currentCode.image
        }
        let image = makeCode(guest.credential, date).flatMap { qrGenerator.cgImage(for: $0) }
        currentCode = (index, guest.credential, image)
        return image
    }

    /// Seconds until the QR changes, in `(0, window length]`.
    func secondsRemaining(at date: Date) -> TimeInterval {
        window.secondsRemaining(at: date)
    }

    var windowLength: TimeInterval {
        window.length
    }

    // MARK: - Private

    private var trimmedName: String {
        guestName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func monthName(of date: Date) -> String {
        var style = Date.FormatStyle().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    private func message(for error: SponsorshipError) -> String {
        switch error {
        case .limitReached:
            "No guest passes left for \(monthName(of: visitDate)). Pick a date in another month."
        case .invalidVisitDate:
            "Guests can be booked from today up to two months ahead."
        case .invalidGuestName:
            "Enter your guest's full name."
        case .api(.offline):
            "You're offline. Sponsoring a guest needs a connection."
        default:
            "The guest pass couldn't be created. Try again in a moment."
        }
    }
}

enum GuestsLoadError: Error, Equatable, LocalizedError {
    case offline
    case unavailable

    init(_ error: SponsorshipError) {
        self = error == .api(.offline) ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. Your guests load once you're online, then their passes work offline too."
        case .unavailable: "Your guests couldn't be loaded. Try again in a moment."
        }
    }
}
