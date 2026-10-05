import CryptoKit
import Foundation
import PoloDomain
import PoloSecurity

/// DEMO ONLY — produces the QR payload a member's phone would show, for the guard app's "Simulate scan"
/// (the simulator has no camera). Each scenario reproduces one real-world case end to end, signed with
/// the demo issuer key, so the guard runs exactly the same verification as for a camera scan.
public struct DemoScanGenerator: Sendable {
    public enum Scenario: String, CaseIterable, Identifiable, Sendable {
        case valid
        /// A guest pass a member sponsored for today, shown from the sponsor's phone.
        case guest
        /// A code captured earlier and shown again — older than the rotation window allows.
        case screenshot
        /// A credential signed by someone other than the club.
        case forgedIssuer
        /// A genuine credential presented from a phone it wasn't issued to.
        case otherDevice
        /// A pass the club revoked; denied once the guard has synced the revocation list.
        case revoked
        case expired

        public var id: Self { self }
    }

    private let validPass: Pass
    private let revokedPass: Pass
    private let window: RotationWindow

    /// - Parameter seed: must contain a non-revoked member pass and a revoked one — the demo seed does.
    public init(seed: MockSeed = .demo, window: RotationWindow = RotationWindow()) {
        let revoked = Set(seed.revokedPassIds)
        guard let validPass = seed.passes.first(where: { !revoked.contains($0.id) }),
              let revokedPass = seed.passes.first(where: { revoked.contains($0.id) })
        else {
            preconditionFailure("The demo seed needs a valid and a revoked pass")
        }
        self.validPass = validPass
        self.revokedPass = revokedPass
        self.window = window
    }

    public func payload(for scenario: Scenario, at date: Date) throws -> String {
        let deviceKey = Curve25519.Signing.PrivateKey()
        let clubIssuer = PassIssuer(signingKey: DemoIssuerKey.privateKey)

        switch scenario {
        case .valid:
            return try present(clubIssuer.issue(pass: validPass, devicePublicKey: deviceKey.publicKey), with: deviceKey, at: date)
        case .guest:
            let visitDay = Calendar.club.dateInterval(of: .day, for: date) ?? DateInterval(start: date, duration: 86_400)
            let guestPass = Pass(
                id: UUID(),
                memberId: UUID(),
                kind: .guest(sponsorId: validPass.memberId),
                validFrom: visitDay.start,
                validUntil: visitDay.end
            )
            return try present(clubIssuer.issue(pass: guestPass, devicePublicKey: deviceKey.publicKey), with: deviceKey, at: date)
        case .screenshot:
            let credential = try clubIssuer.issue(pass: validPass, devicePublicKey: deviceKey.publicKey)
            return try present(credential, with: deviceKey, at: date.addingTimeInterval(-3 * window.length))
        case .forgedIssuer:
            let forger = PassIssuer(signingKey: Curve25519.Signing.PrivateKey())
            return try present(forger.issue(pass: validPass, devicePublicKey: deviceKey.publicKey), with: deviceKey, at: date)
        case .otherDevice:
            let credential = try clubIssuer.issue(pass: validPass, devicePublicKey: deviceKey.publicKey)
            return try present(credential, with: Curve25519.Signing.PrivateKey(), at: date)
        case .revoked:
            return try present(clubIssuer.issue(pass: revokedPass, devicePublicKey: deviceKey.publicKey), with: deviceKey, at: date)
        case .expired:
            let lapsed = Pass(
                id: UUID(),
                memberId: validPass.memberId,
                kind: .member,
                validFrom: date.addingTimeInterval(-365 * 86_400),
                validUntil: date.addingTimeInterval(-86_400)
            )
            return try present(clubIssuer.issue(pass: lapsed, devicePublicKey: deviceKey.publicKey), with: deviceKey, at: date)
        }
    }

    private func present(_ credential: SignedCredential, with deviceKey: Curve25519.Signing.PrivateKey, at date: Date) throws -> String {
        try PassPresenter(deviceKey: deviceKey, window: window).qrPayload(for: credential, at: date)
    }
}
