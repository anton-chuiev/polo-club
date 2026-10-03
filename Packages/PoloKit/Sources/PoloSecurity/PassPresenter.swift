import CryptoKit
import Foundation

/// Member device side: turns a cached credential into the QR payload for the current rotation window.
/// Works offline — needs only the credential and this device's private key.
public struct PassPresenter: Sendable {
    private let deviceKey: Curve25519.Signing.PrivateKey
    private let window: RotationWindow

    public init(deviceKey: Curve25519.Signing.PrivateKey, window: RotationWindow = RotationWindow()) {
        self.deviceKey = deviceKey
        self.window = window
    }

    public func qrPayload(for credential: SignedCredential, at date: Date) throws -> String {
        let index = window.index(at: date)
        let message = PresentationToken.deviceMessage(credentialPayload: credential.payload, window: index)
        let signature = try deviceKey.signature(for: message)
        return PresentationToken(credential: credential, window: index, deviceSignature: signature).encoded
    }
}
