import Foundation
import PoloDomain

package struct MemberDTO: Codable, Sendable {
    package struct VehicleDTO: Codable, Sendable {
        package let plate: String
    }

    package let id: UUID
    package let fullName: String
    package let tier: String
    package let photoUrl: URL?
    package let vehicles: [VehicleDTO]

    package init(_ member: Member) {
        id = member.id
        fullName = member.fullName
        tier = member.tier.rawValue
        photoUrl = member.photoURL
        vehicles = member.vehicles.map { VehicleDTO(plate: $0.plate) }
    }

    package func toDomain() throws -> Member {
        guard let tier = Member.Tier(rawValue: tier) else { throw DTOMappingError(field: "tier") }
        return Member(
            id: id,
            fullName: fullName,
            tier: tier,
            photoURL: photoUrl,
            vehicles: vehicles.map { Vehicle(plate: $0.plate) }
        )
    }
}
