import Foundation
import PoloDesign
import PoloDomain
import Testing
@testable import PoloGuard

@MainActor
struct ScanResultContentTests {
    let validFrom = Demo.now.addingTimeInterval(-86_400)
    let validUntil = Demo.now.addingTimeInterval(86_400)

    @Test("An allowed pass shows its kind and the first block of its id", arguments: [
        (PassKind.member, "Member pass · A1B2C3D4"),
        (.guest(sponsorId: UUID()), "Guest pass · A1B2C3D4"),
    ])
    func allowedHeadline(kind: PassKind, headline: String) throws {
        let pass = Pass(id: Demo.passId, memberId: UUID(), kind: kind, validFrom: validFrom, validUntil: validUntil)

        let content = try #require(ScanResultContent(.decided(GateVerdict(decision: .allow(pass)), isLogged: true)))

        #expect(content.status == .allowed)
        #expect(content.headline == headline)
    }

    @Test("An allowed guest pass shows the GUEST badge and its visit day in club time")
    func allowedGuest() throws {
        // 00:00 at the club is still the previous day in UTC.
        let visitDay = try Date("2026-10-12T00:00:00+02:00", strategy: .iso8601)
        let pass = Pass(
            id: Demo.passId, memberId: UUID(), kind: .guest(sponsorId: UUID()),
            validFrom: visitDay, validUntil: visitDay.addingTimeInterval(86_400)
        )

        let content = try #require(ScanResultContent(.decided(GateVerdict(decision: .allow(pass)), isLogged: true)))

        #expect(content.isGuest)
        // Formatted in UTC this would read the 11th.
        let detail = try #require(content.detail)
        #expect(detail.contains("12"))
        #expect(!detail.contains("11"))
    }

    @Test("A member pass or a denied guest pass shows no GUEST badge")
    func noGuestBadge() throws {
        let member = Pass(id: Demo.passId, memberId: UUID(), kind: .member, validFrom: validFrom, validUntil: validUntil)
        let guest = Pass(id: Demo.passId, memberId: UUID(), kind: .guest(sponsorId: UUID()), validFrom: validFrom, validUntil: validUntil)

        let allowedMember = try #require(ScanResultContent(.decided(GateVerdict(decision: .allow(member)), isLogged: true)))
        let deniedGuest = try #require(ScanResultContent(.decided(GateVerdict(decision: .deny(.revoked, pass: guest)), isLogged: true)))

        #expect(!allowedMember.isGuest)
        #expect(!deniedGuest.isGuest)
    }

    @Test("A decision that couldn't be logged shows the warning")
    func unloggedDecisionWarns() throws {
        let content = try #require(ScanResultContent(.decided(GateVerdict(decision: .deny(.revoked, pass: nil)), isLogged: false)))

        #expect(content.status == .denied)
        #expect(content.showsLogWarning)
    }

    @Test("Unreadable local data made no decision, so there's no log warning")
    func cannotVerifyHasNoLogWarning() throws {
        let content = try #require(ScanResultContent(.cannotVerify))

        #expect(content.status == .denied)
        #expect(!content.showsLogWarning)
    }

    @Test("A re-entry shows when and where the pass was already let in")
    func alreadyEnteredShowsEarlierEntry() throws {
        let earlier = ScanEvent(id: UUID(), passId: Demo.passId, gateId: "main-gate", scannedAt: Demo.now, decision: .allowed)
        let verdict = GateVerdict(decision: .deny(.alreadyEntered, pass: nil), earlierEntry: earlier)

        let content = try #require(ScanResultContent(.decided(verdict, isLogged: true)))

        #expect(content.headline == "Already entered")
        let time = Demo.now.formatted(date: .omitted, time: .shortened)
        #expect(content.detail?.hasSuffix("Entered at \(time) · main-gate.") == true)
    }

    @Test("There's nothing to show while scanning or verifying", arguments: [GateViewModel.State.scanning, .verifying])
    func noContentWithoutResult(state: GateViewModel.State) {
        #expect(ScanResultContent(state) == nil)
    }
}
