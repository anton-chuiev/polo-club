import CryptoKit
import Foundation

/// DEMO FIXTURE — NOT A SECRET. The club's credential-signing key, hard-coded so the mock server
/// and `ClubKeys.demoIssuerPublicKey` agree across launches. A real issuer key lives only on the server (HSM/KMS).
enum DemoIssuerKey {
    static let privateKey: Curve25519.Signing.PrivateKey = {
        let raw = Data(base64Encoded: "Ya3/L/KAZqirsip50SVI0JF4Ed/qG7z1wr1EL8vCgrI=") ?? Data()
        // A malformed constant is a programmer error caught by `DemoIssuerKeyTests`, not a runtime condition.
        return try! Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    }()
}
