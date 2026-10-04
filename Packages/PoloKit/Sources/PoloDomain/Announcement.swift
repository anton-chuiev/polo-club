import Foundation

/// A club notice in the member's Updates feed. Club-wide, not personal data.
public struct Announcement: Identifiable, Hashable, Codable, Sendable {
    public enum Category: String, Hashable, Codable, Sendable, CaseIterable {
        case match
        case facilities
        case members
        case urgent
    }

    public let id: UUID
    public let title: String
    public let body: String
    public let category: Category
    public let publishedAt: Date
    /// Pinned notices stay at the top of the feed regardless of age.
    public let isPinned: Bool
    /// A `ClubEvent` the notice is about, e.g. a rescheduled match.
    public let relatedEventId: UUID?

    public init(
        id: UUID, title: String, body: String, category: Category,
        publishedAt: Date, isPinned: Bool = false, relatedEventId: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.category = category
        self.publishedAt = publishedAt
        self.isPinned = isPinned
        self.relatedEventId = relatedEventId
    }
}
