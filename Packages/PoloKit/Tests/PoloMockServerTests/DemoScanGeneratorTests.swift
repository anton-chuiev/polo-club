import Foundation
import PoloDomain
import PoloSecurity
import Testing
@testable import PoloMockServer

struct DemoScanGeneratorTests {
    let generator = DemoScanGenerator()
    /// What the guard app verifies with: the bundled club key and the revocation list after a sync.
    let verifier = PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey)
    let revoked = Set(MockSeed.demo.revokedPassIds)

    @Test("A valid scenario is allowed for the seeded member pass")
    func validIsAllowed() throws {
        let payload = try generator.payload(for: .valid, at: Demo.now)

        guard case .allow(let pass) = verifier.verify(payload, at: Demo.now, revokedPassIds: revoked) else {
            Issue.record("Expected the valid scenario to be allowed")
            return
        }
        #expect(pass.id == Demo.passId)
    }

    @Test("The guest scenario is a guest pass sponsored by the seeded member, valid for today's club day")
    func guestIsAllowedToday() throws {
        let payload = try generator.payload(for: .guest, at: Demo.now)

        guard case .allow(let pass) = verifier.verify(payload, at: Demo.now, revokedPassIds: revoked) else {
            Issue.record("Expected the guest scenario to be allowed")
            return
        }
        #expect(pass.kind == .guest(sponsorId: Demo.memberId))
        #expect(pass.validFrom == Calendar.club.startOfDay(for: Demo.now))
        #expect(pass.validUntil == pass.validFrom.addingTimeInterval(86_400))
    }

    @Test(
        "Each failure scenario is denied for the reason it simulates",
        arguments: [
            (DemoScanGenerator.Scenario.screenshot, DenyReason.staleCode),
            (.forgedIssuer, .invalidIssuerSignature),
            (.otherDevice, .invalidDeviceSignature),
            (.revoked, .revoked),
            (.expired, .expired),
        ]
    )
    func failureScenarios(scenario: DemoScanGenerator.Scenario, reason: DenyReason) throws {
        let payload = try generator.payload(for: scenario, at: Demo.now)

        #expect(ScanDecision(verifier.verify(payload, at: Demo.now, revokedPassIds: revoked)) == .denied(reason))
    }

    @Test("Before the revocation list is synced, the revoked scenario still passes the offline checks")
    func revokedNeedsSyncedList() throws {
        let payload = try generator.payload(for: .revoked, at: Demo.now)

        guard case .allow(let pass) = verifier.verify(payload, at: Demo.now, revokedPassIds: []) else {
            Issue.record("Expected an allow without a revocation list")
            return
        }
        #expect(pass.id == Demo.revokedPassId)
    }
}
