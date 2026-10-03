import Foundation
import PoloDomain

/// A pass issued by the club server and bound to one device's public key.
///
/// `payload` holds the exact bytes the issuer signed. They are stored and verified as-is,
/// never re-encoded, so JSON key order or float formatting can't break a signature.
public struct SignedCredential: Hashable, Codable, Sendable {
    public let payload: Data
    public let signature: Data

    public init(payload: Data, signature: Data) {
        self.payload = payload
        self.signature = signature
    }
}

/// Wire shape of a credential payload. Short keys keep the QR code small.
struct CredentialClaims: Codable, Equatable {
    static let currentVersion = 1

    enum Kind: String, Codable {
        case member, guest
    }

    let version: Int
    let passId: UUID
    let memberId: UUID
    let kind: Kind
    let sponsorId: UUID?
    let validFrom: Date
    let validUntil: Date
    let devicePublicKey: Data

    enum CodingKeys: String, CodingKey {
        case version = "v"
        case passId = "pid"
        case memberId = "mid"
        case kind = "k"
        case sponsorId = "sid"
        case validFrom = "vf"
        case validUntil = "vu"
        case devicePublicKey = "dk"
    }

    init(pass: Pass, devicePublicKey: Data) {
        version = Self.currentVersion
        passId = pass.id
        memberId = pass.memberId
        switch pass.kind {
        case .member:
            kind = .member
            sponsorId = nil
        case .guest(let sponsor):
            kind = .guest
            sponsorId = sponsor
        }
        validFrom = pass.validFrom
        validUntil = pass.validUntil
        self.devicePublicKey = devicePublicKey
    }

    /// `nil` when a guest credential has no sponsor.
    var pass: Pass? {
        let passKind: PassKind
        switch kind {
        case .member:
            passKind = .member
        case .guest:
            guard let sponsorId else { return nil }
            passKind = .guest(sponsorId: sponsorId)
        }
        return Pass(id: passId, memberId: memberId, kind: passKind, validFrom: validFrom, validUntil: validUntil)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> CredentialClaims {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(CredentialClaims.self, from: data)
    }
}
