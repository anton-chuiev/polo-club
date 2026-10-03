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

        let content = try #require(ScanResultContent(.decided(.allow(pass), isLogged: true)))

        #expect(content.status == .allowed)
        #expect(content.headline == headline)
    }

    @Test("A decision that couldn't be logged shows the warning")
    func unloggedDecisionWarns() throws {
        let content = try #require(ScanResultContent(.decided(.deny(.revoked), isLogged: false)))

        #expect(content.status == .denied)
        #expect(content.showsLogWarning)
    }

    @Test("An unreadable revocation list made no decision, so there's no log warning")
    func unavailableListHasNoLogWarning() throws {
        let content = try #require(ScanResultContent(.revocationListUnavailable))

        #expect(content.status == .denied)
        #expect(!content.showsLogWarning)
    }

    @Test("There's nothing to show while scanning or verifying", arguments: [GateViewModel.State.scanning, .verifying])
    func noContentWithoutResult(state: GateViewModel.State) {
        #expect(ScanResultContent(state) == nil)
    }
}
