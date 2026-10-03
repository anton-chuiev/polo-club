import Foundation

/// What the member's QR code encodes:
/// `PC1.<b64url(credential payload)>.<b64url(issuer signature)>.<window>.<b64url(device signature)>`
struct PresentationToken: Equatable {
    static let versionPrefix = "PC1"

    enum DecodingError: Error, Equatable {
        case malformed
        case unsupportedVersion
    }

    let credential: SignedCredential
    let window: UInt64
    let deviceSignature: Data

    /// The bytes the device signs: credential payload followed by the window as big-endian UInt64.
    static func deviceMessage(credentialPayload: Data, window: UInt64) -> Data {
        var message = credentialPayload
        withUnsafeBytes(of: window.bigEndian) { message.append(contentsOf: $0) }
        return message
    }

    var deviceMessage: Data {
        Self.deviceMessage(credentialPayload: credential.payload, window: window)
    }

    var encoded: String {
        [
            Self.versionPrefix,
            credential.payload.base64URLEncodedString(),
            credential.signature.base64URLEncodedString(),
            String(window),
            deviceSignature.base64URLEncodedString(),
        ].joined(separator: ".")
    }

    init(credential: SignedCredential, window: UInt64, deviceSignature: Data) {
        self.credential = credential
        self.window = window
        self.deviceSignature = deviceSignature
    }

    init(decoding string: String) throws(DecodingError) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard let prefix = parts.first, prefix.hasPrefix("PC") else { throw .malformed }
        guard prefix == Self.versionPrefix else { throw .unsupportedVersion }
        guard parts.count == 5,
              let payload = Data(base64URLEncoded: parts[1]),
              let issuerSignature = Data(base64URLEncoded: parts[2]),
              let window = UInt64(parts[3]),
              let deviceSignature = Data(base64URLEncoded: parts[4])
        else { throw .malformed }

        self.init(
            credential: SignedCredential(payload: payload, signature: issuerSignature),
            window: window,
            deviceSignature: deviceSignature
        )
    }
}

extension Data {
    /// RFC 4648 §5 base64url without padding — safe inside a QR code and a URL.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URLEncoded string: some StringProtocol) {
        guard string.isEmpty == false else { return nil }
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
