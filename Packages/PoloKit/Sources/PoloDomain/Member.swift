import Foundation

public struct Member: Identifiable, Hashable, Codable, Sendable {
    public enum Tier: String, Hashable, Codable, Sendable {
        case full, junior, social
    }

    public let id: UUID
    public var fullName: String
    public var tier: Tier
    public var photoURL: URL?
    public var vehicles: [Vehicle]

    public init(id: UUID, fullName: String, tier: Tier, photoURL: URL? = nil, vehicles: [Vehicle] = []) {
        self.id = id
        self.fullName = fullName
        self.tier = tier
        self.photoURL = photoURL
        self.vehicles = vehicles
    }
}

public struct Vehicle: Hashable, Codable, Sendable {
    public var plate: String

    public init(plate: String) {
        self.plate = plate
    }
}
