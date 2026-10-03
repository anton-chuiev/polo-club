import CryptoKit
import Foundation

/// Public keys the apps bundle to verify club-issued credentials offline.
public enum ClubKeys {
    /// DEMO FIXTURE — the public half of the mock server's `DemoIssuerKey`. A real club would ship
    /// its production issuer public key here; the private half never leaves the server.
    public static let demoIssuerPublicKey: Curve25519.Signing.PublicKey = {
        let raw = Data(base64Encoded: "x7SVFq/uPgL0PIRJ2pPN7HPnQmn7GwXFL8E+0qboed4=") ?? Data()
        // A malformed constant is a programmer error caught by `DemoIssuerKeyTests`, not a runtime condition.
        return try! Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }()
}
