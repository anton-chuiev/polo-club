import Foundation
import PoloData
import Testing

struct SponsorshipDTOTests {
    @Test("A club day is written in club time, whatever the instant's UTC date")
    func clubDayString() throws {
        // 23:30 UTC on 11 Oct is already 01:30 on 12 Oct at the club.
        let instant = try Date("2026-10-11T23:30:00Z", strategy: .iso8601)

        #expect(ClubDay.string(from: instant) == "2026-10-12")
    }

    @Test("A club day reads back as the start of that day in club time")
    func clubDayDate() throws {
        #expect(ClubDay.date(from: "2026-10-12") == (try Date("2026-10-12T00:00:00+02:00", strategy: .iso8601)))
    }

    @Test("Anything but a real yyyy-MM-dd date is rejected", arguments: [
        "2026-02-30", "2026-13-01", "2026-1-05", "12/10/2026", "2026-10-12T00:00", "",
    ])
    func invalidClubDay(string: String) {
        #expect(ClubDay.date(from: string) == nil)
    }

    @Test("Hex round-trips any bytes")
    func hexRoundTrip() {
        let data = Data([0x00, 0x0F, 0xA0, 0xFF])

        #expect(data.hexString == "000fa0ff")
        #expect(Data(hexString: "000FA0ff") == data)
    }

    @Test("Odd-length or non-hex strings are rejected", arguments: ["abc", "zz", "0x01"])
    func invalidHex(string: String) {
        #expect(Data(hexString: string) == nil)
    }
}
