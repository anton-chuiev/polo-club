import Foundation
import Testing
@testable import PoloSecurity

struct RotationWindowTests {
    let sut = RotationWindow(length: 30)

    @Test("Index is floor(unixTime / length)", arguments: [
        (1_800_000_000.0, UInt64(60_000_000)),
        (1_800_000_029.999, UInt64(60_000_000)),
        (1_800_000_030.0, UInt64(60_000_001)),
    ])
    func index(unixTime: TimeInterval, expected: UInt64) {
        #expect(sut.index(at: Date(timeIntervalSince1970: unixTime)) == expected)
    }

    @Test("Dates before 1970 clamp to window 0")
    func preEpochClamps() {
        #expect(sut.index(at: Date(timeIntervalSince1970: -100)) == 0)
    }

    @Test("Seconds remaining counts down to the next rotation", arguments: [
        (1_800_000_000.0, 30.0),
        (1_800_000_012.0, 18.0),
        (1_800_000_029.0, 1.0),
    ])
    func secondsRemaining(unixTime: TimeInterval, expected: TimeInterval) {
        #expect(sut.secondsRemaining(at: Date(timeIntervalSince1970: unixTime)) == expected)
    }
}
