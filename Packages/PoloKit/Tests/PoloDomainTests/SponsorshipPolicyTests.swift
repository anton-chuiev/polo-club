import Foundation
import PoloDomain
import Testing

struct SponsorshipPolicyTests {
    let policy = SponsorshipPolicy(monthlyLimit: 4, bookingHorizonDays: 60)
    /// 23:30 on 30 Sep in club time (UTC+2) — already 1 Oct in no time zone, but still September at the club.
    let lateEvening = clubDate("2026-09-30T23:30:00")

    // MARK: - Booking window

    @Test("Today and the last day of the horizon are bookable; yesterday and the day after aren't", arguments: [
        ("2026-09-30T00:00:00", true),
        ("2026-11-29T00:00:00", true),
        ("2026-09-29T00:00:00", false),
        ("2026-11-30T00:00:00", false),
    ])
    func bookableDays(day: String, isBookable: Bool) {
        #expect(policy.isBookable(clubDate(day), now: lateEvening) == isBookable)
    }

    @Test("Any time on a bookable day counts as that day")
    func timeWithinDayIsIgnored() {
        #expect(policy.isBookable(clubDate("2026-11-29T23:59:00"), now: lateEvening))
    }

    // MARK: - Monthly limit

    @Test("Only visits in the same club month count towards the limit")
    func countsVisitsInMonth() {
        let sponsorships = [
            Sponsorship.fixture(visit: "2026-10-01"),
            .fixture(visit: "2026-10-31"),
            .fixture(visit: "2026-11-01"),
            .fixture(visit: "2026-09-30"),
        ]

        #expect(policy.used(by: sponsorships, inMonthOf: clubDate("2026-10-15T12:00:00")) == 2)
        #expect(policy.remaining(after: sponsorships, inMonthOf: clubDate("2026-10-15T12:00:00")) == 2)
    }

    @Test("A month is taken in club time, not UTC")
    func monthUsesClubTimeZone() {
        // 1 Oct 00:30 at the club is still 30 Sep in UTC.
        let sponsorships = [Sponsorship.fixture(visit: "2026-10-01")]

        #expect(policy.used(by: sponsorships, inMonthOf: clubDate("2026-10-01T00:30:00")) == 1)
        #expect(policy.used(by: sponsorships, inMonthOf: lateEvening) == 0)
    }

    @Test("Remaining never goes below zero")
    func remainingIsClamped() {
        let sponsorships = (1...5).map { Sponsorship.fixture(visit: String(format: "2026-10-%02d", $0)) }

        #expect(policy.remaining(after: sponsorships, inMonthOf: clubDate("2026-10-15T12:00:00")) == 0)
    }

    // MARK: - Status & cancel

    @Test("A guest pass is upcoming before its day, today during it, and past after it", arguments: [
        ("2026-10-11T23:59:59", Sponsorship.Status.upcoming),
        ("2026-10-12T00:00:00", .today),
        ("2026-10-12T23:59:59", .today),
        ("2026-10-13T00:00:00", .past),
    ])
    func status(at time: String, expected: Sponsorship.Status) {
        #expect(Sponsorship.fixture(visit: "2026-10-12").status(at: clubDate(time)) == expected)
    }

    @Test("A guest pass can be cancelled only before its day", arguments: [
        ("2026-10-11T23:59:59", true),
        ("2026-10-12T00:00:00", false),
        ("2026-10-13T09:00:00", false),
    ])
    func canCancel(at time: String, expected: Bool) {
        #expect(policy.canCancel(.fixture(visit: "2026-10-12"), now: clubDate(time)) == expected)
    }
}

/// A wall-clock time at the club (UTC+2, no daylight saving), as `yyyy-MM-ddTHH:mm:ss`.
func clubDate(_ local: String) -> Date {
    // A fixed-format literal from the tests; it always parses.
    try! Date("\(local)+02:00", strategy: .iso8601)
}

extension Sponsorship {
    /// A guest pass for the whole club day `visit` (`yyyy-MM-dd`).
    static func fixture(visit: String) -> Sponsorship {
        let start = clubDate("\(visit)T00:00:00")
        let pass = Pass(
            id: UUID(), memberId: UUID(), kind: .guest(sponsorId: UUID()),
            validFrom: start, validUntil: start.addingTimeInterval(86_400)
        )
        return Sponsorship(id: UUID(), guestName: "Guest", pass: pass)
    }
}
