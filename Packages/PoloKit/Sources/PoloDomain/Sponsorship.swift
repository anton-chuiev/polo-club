import Foundation

/// A guest a member vouched for, and the date-bound guest pass the club issued for the visit.
public struct Sponsorship: Identifiable, Hashable, Codable, Sendable {
    public enum Status: Equatable, Sendable {
        case upcoming
        /// The guest pass is valid right now.
        case today
        case past
    }

    /// Long enough for any real full name; the app and the server both enforce it.
    public static let maxGuestNameLength = 80

    public let id: UUID
    /// Shown only in the sponsor's app; never in the credential, the logs or at the gate.
    public let guestName: String
    /// Kind `.guest(sponsorId:)`, valid for the visit's club day.
    public let pass: Pass

    public init(id: UUID, guestName: String, pass: Pass) {
        self.id = id
        self.guestName = guestName
        self.pass = pass
    }

    /// Start of the visit's club day.
    public var visitDate: Date {
        pass.validFrom
    }

    public func status(at date: Date) -> Status {
        if date < pass.validFrom { return .upcoming }
        if date < pass.validUntil { return .today }
        return .past
    }
}

/// The club's rules for sponsoring guests. The server enforces them; the app applies the same ones to explain
/// a refusal before the member submits.
public struct SponsorshipPolicy: Hashable, Codable, Sendable {
    public static let club = SponsorshipPolicy(monthlyLimit: 4, bookingHorizonDays: 60)

    /// Guest passes per member per calendar month of the visit (club time); cancelled ones don't count.
    public let monthlyLimit: Int
    /// How many days after today a visit can be booked.
    public let bookingHorizonDays: Int

    public init(monthlyLimit: Int, bookingHorizonDays: Int) {
        self.monthlyLimit = monthlyLimit
        self.bookingHorizonDays = bookingHorizonDays
    }

    /// Start of the first and of the last club day a visit can be booked for.
    public func bookableDays(from now: Date, calendar: Calendar = .club) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: now)
        let last = calendar.date(byAdding: .day, value: bookingHorizonDays, to: today) ?? today
        return today...last
    }

    public func isBookable(_ visitDate: Date, now: Date, calendar: Calendar = .club) -> Bool {
        bookableDays(from: now, calendar: calendar).contains(calendar.startOfDay(for: visitDate))
    }

    /// Guest passes already taken in the month containing `date`.
    public func used(by sponsorships: [Sponsorship], inMonthOf date: Date, calendar: Calendar = .club) -> Int {
        sponsorships.filter { calendar.isDate($0.visitDate, equalTo: date, toGranularity: .month) }.count
    }

    public func remaining(after sponsorships: [Sponsorship], inMonthOf date: Date, calendar: Calendar = .club) -> Int {
        max(monthlyLimit - used(by: sponsorships, inMonthOf: date, calendar: calendar), 0)
    }

    /// Only before the visit day: once the pass is valid the guest may already be on the grounds.
    public func canCancel(_ sponsorship: Sponsorship, now: Date) -> Bool {
        sponsorship.status(at: now) == .upcoming
    }
}

extension Calendar {
    /// Gregorian in the club's time zone: visit days, months and the schedule read as on the club board,
    /// wherever the phone is.
    public static var club: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClubEvent.clubTimeZone
        return calendar
    }
}
