import Foundation
import PoloData
import PoloDomain

/// Initial state of a `MockServer`. `demo` is loaded from the bundled JSON fixtures (fictional people).
public struct MockSeed: Sendable {
    public var members: [Member]
    /// Phone number → member id, for OTP sign-in.
    public var phones: [String: UUID]
    public var passes: [Pass]
    /// Gate id → PIN, for guard sign-in.
    public var guardPins: [String: String]
    /// Passes already revoked when the server starts (e.g. a reported lost card), in revocation order.
    public var revokedPassIds: [UUID]
    /// The POPIA consent text members agree to when the server starts.
    public var consentPolicy: ConsentPolicy

    public init(
        members: [Member],
        phones: [String: UUID],
        passes: [Pass],
        guardPins: [String: String],
        revokedPassIds: [UUID] = [],
        consentPolicy: ConsentPolicy
    ) {
        self.members = members
        self.phones = phones
        self.passes = passes
        self.guardPins = guardPins
        self.revokedPassIds = revokedPassIds
        self.consentPolicy = consentPolicy
    }

    public static let demo: MockSeed = {
        do {
            return try loadFixtures()
        } catch {
            // The fixtures ship inside this module; failing to read them is a build defect, not a runtime state.
            preconditionFailure("Mock server fixtures are missing or malformed: \(error)")
        }
    }()

    private static func loadFixtures() throws -> MockSeed {
        let members = try fixture([MemberFixture].self, named: "members")
        let passes = try fixture([PassFixture].self, named: "passes")
        let guards = try fixture([GuardFixture].self, named: "guards")
        let consentPolicy = try fixture(ConsentPolicyDTO.self, named: "consent-policy")
        return try MockSeed(
            members: members.map { try $0.member.toDomain() },
            phones: Dictionary(uniqueKeysWithValues: members.map { ($0.phone, $0.member.id) }),
            passes: passes.map(\.pass),
            guardPins: Dictionary(uniqueKeysWithValues: guards.map { ($0.gateId, $0.pin) }),
            revokedPassIds: passes.filter { $0.revoked == true }.map(\.id),
            consentPolicy: try consentPolicy.toDomain()
        )
    }

    private static func fixture<T: Decodable>(_ type: T.Type, named name: String) throws -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONCoding.decoder.decode(T.self, from: Data(contentsOf: url))
    }
}

private struct MemberFixture: Decodable {
    let phone: String
    let member: MemberDTO
}

private struct PassFixture: Decodable {
    let id: UUID
    let memberId: UUID
    let validFrom: Date
    let validUntil: Date
    let revoked: Bool?

    var pass: Pass {
        Pass(id: id, memberId: memberId, kind: .member, validFrom: validFrom, validUntil: validUntil)
    }
}

private struct GuardFixture: Decodable {
    let gateId: String
    let pin: String
}
