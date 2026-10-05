import Foundation

/// What the club may use a member's personal data for (POPIA: consent is given per purpose).
public enum ConsentPurpose: String, CaseIterable, Hashable, Codable, Sendable {
    /// Issuing the digital pass and logging gate scans — the club can't admit a member without it.
    case accessControl
    case clubUpdates
}

/// The consent text the member agrees to. A new `version` means the member must agree again.
public struct ConsentPolicy: Hashable, Sendable {
    public struct Item: Hashable, Sendable {
        public let purpose: ConsentPurpose
        public let title: String
        /// Plain language: what is collected and why.
        public let summary: String
        public let isRequired: Bool

        public init(purpose: ConsentPurpose, title: String, summary: String, isRequired: Bool) {
            self.purpose = purpose
            self.title = title
            self.summary = summary
            self.isRequired = isRequired
        }
    }

    public let version: Int
    public let items: [Item]

    public init(version: Int, items: [Item]) {
        self.version = version
        self.items = items
    }

    public var requiredPurposes: Set<ConsentPurpose> {
        Set(items.filter(\.isRequired).map(\.purpose))
    }

    /// A member may use the app once they agreed to this exact version, including every required purpose.
    public func isSatisfied(by record: ConsentRecord?) -> Bool {
        guard let record, record.version == version else { return false }
        return requiredPurposes.isSubset(of: record.grantedPurposes)
    }
}

/// One recorded choice — an agreement, or a withdrawal when a required purpose is missing.
/// Codable so the app can keep the latest accepted one for an offline launch.
public struct ConsentRecord: Hashable, Codable, Sendable {
    public let version: Int
    public let grantedPurposes: Set<ConsentPurpose>
    public let recordedAt: Date

    public init(version: Int, grantedPurposes: Set<ConsentPurpose>, recordedAt: Date) {
        self.version = version
        self.grantedPurposes = grantedPurposes
        self.recordedAt = recordedAt
    }
}

extension ConsentRecord {
    private enum CodingKeys: String, CodingKey {
        case version, grantedPurposes, recordedAt
    }

    /// Tolerant reader: a purpose this build doesn't know (e.g. one a later policy version dropped) is skipped,
    /// so an older saved record still opens the app offline until the new version is checked online.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        grantedPurposes = ConsentPurpose.known(try container.decode([String].self, forKey: .grantedPurposes))
        recordedAt = try container.decode(Date.self, forKey: .recordedAt)
    }
}

extension ConsentPurpose {
    /// The purposes among `rawValues` this build knows; the rest are dropped.
    public static func known(_ rawValues: [String]) -> Set<ConsentPurpose> {
        Set(rawValues.compactMap(ConsentPurpose.init(rawValue:)))
    }
}
