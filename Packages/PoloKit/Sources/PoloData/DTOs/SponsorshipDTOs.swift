import Foundation
import PoloDomain
import PoloSecurity

/// A sponsored guest as the server sends it. The visit day and the pass travel only inside the club-signed credential,
/// so the app reads them from bytes it can verify.
package struct SponsorshipDTO: Codable, Sendable {
    package let id: UUID
    package let guestName: String
    package let credential: CredentialDTO

    package init(id: UUID, guestName: String, credential: SignedCredential) {
        self.id = id
        self.guestName = guestName
        self.credential = CredentialDTO(credential)
    }
}

/// `GET /sponsorships`: the club's rules and the member's guests from the start of this month on.
package struct SponsorshipListDTO: Codable, Sendable {
    package let monthlyLimit: Int
    package let bookingHorizonDays: Int
    package let sponsorships: [SponsorshipDTO]

    package init(policy: SponsorshipPolicy, sponsorships: [SponsorshipDTO]) {
        monthlyLimit = policy.monthlyLimit
        bookingHorizonDays = policy.bookingHorizonDays
        self.sponsorships = sponsorships
    }

    var policy: SponsorshipPolicy {
        SponsorshipPolicy(monthlyLimit: monthlyLimit, bookingHorizonDays: bookingHorizonDays)
    }
}

package struct SponsorshipRequestDTO: Codable, Sendable {
    package let guestName: String
    /// A club day, `yyyy-MM-dd` — the server decides when that day starts and ends.
    package let visitDate: String
    package let devicePublicKey: Data
}

/// A club day on the wire: `yyyy-MM-dd` in the club's time zone, so the visit doesn't shift with the phone's zone.
package enum ClubDay {
    package static func string(from date: Date, calendar: Calendar = .club) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// Start of that day in club time; `nil` for anything but a real `yyyy-MM-dd` date.
    package static func date(from string: String, calendar: Calendar = .club) -> Date? {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        // Rejects 2026-02-30 and the like instead of rolling over into March.
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }
}

/// Hex keeps a key in a query string free of `+`, `/` and `=`.
extension Data {
    package var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    package init?(hexString: String) {
        guard hexString.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hexString.count / 2)
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            guard let byte = UInt8(hexString[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
