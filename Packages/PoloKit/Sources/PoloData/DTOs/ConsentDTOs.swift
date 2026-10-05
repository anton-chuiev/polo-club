import Foundation
import PoloDomain

package struct ConsentPolicyDTO: Codable, Sendable {
    package struct ItemDTO: Codable, Sendable {
        package let purpose: String
        package let title: String
        package let summary: String
        package let required: Bool
    }

    package let version: Int
    package let items: [ItemDTO]

    package init(_ policy: ConsentPolicy) {
        version = policy.version
        items = policy.items.map {
            ItemDTO(purpose: $0.purpose.rawValue, title: $0.title, summary: $0.summary, required: $0.isRequired)
        }
    }

    /// A purpose this client doesn't know can't be shown or agreed to, so the whole policy is rejected.
    package func toDomain() throws -> ConsentPolicy {
        let items = try items.map { item in
            guard let purpose = ConsentPurpose(rawValue: item.purpose) else { throw DTOMappingError(field: "purpose") }
            return ConsentPolicy.Item(purpose: purpose, title: item.title, summary: item.summary, isRequired: item.required)
        }
        return ConsentPolicy(version: version, items: items)
    }
}

package struct ConsentRecordDTO: Codable, Sendable {
    package let version: Int
    package let grantedPurposes: [String]
    package let recordedAt: Date

    package init(_ record: ConsentRecord) {
        version = record.version
        grantedPurposes = record.grantedPurposes.map(\.rawValue).sorted()
        recordedAt = record.recordedAt
    }

    /// Tolerant: a purpose this client doesn't know can't gate anything here, so it's dropped rather than failing the record.
    package func toDomain() -> ConsentRecord {
        ConsentRecord(version: version, grantedPurposes: ConsentPurpose.known(grantedPurposes), recordedAt: recordedAt)
    }
}

package struct ConsentAcceptRequestDTO: Codable, Sendable {
    package let version: Int
    package let grantedPurposes: [String]

    package init(version: Int, grantedPurposes: Set<ConsentPurpose>) {
        self.version = version
        self.grantedPurposes = grantedPurposes.map(\.rawValue).sorted()
    }

    package func purposes() throws -> Set<ConsentPurpose> {
        try ConsentPurpose.set(grantedPurposes)
    }
}

private extension ConsentPurpose {
    static func set(_ rawValues: [String]) throws -> Set<ConsentPurpose> {
        Set(try rawValues.map { raw in
            guard let purpose = ConsentPurpose(rawValue: raw) else { throw DTOMappingError(field: "grantedPurposes") }
            return purpose
        })
    }
}
