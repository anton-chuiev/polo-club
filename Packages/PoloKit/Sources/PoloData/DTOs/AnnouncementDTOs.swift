import Foundation
import PoloDomain

package struct AnnouncementDTO: Codable, Sendable {
    package let id: UUID
    package let title: String
    package let body: String
    /// `match`, `facilities`, `members` or `urgent`.
    package let category: String
    package let publishedAt: Date
    package let pinned: Bool
    package let relatedEventId: UUID?

    package init(
        id: UUID, title: String, body: String, category: String,
        publishedAt: Date, pinned: Bool, relatedEventId: UUID?
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.category = category
        self.publishedAt = publishedAt
        self.pinned = pinned
        self.relatedEventId = relatedEventId
    }

    package init(_ announcement: Announcement) {
        id = announcement.id
        title = announcement.title
        body = announcement.body
        category = announcement.category.rawValue
        publishedAt = announcement.publishedAt
        pinned = announcement.isPinned
        relatedEventId = announcement.relatedEventId
    }

    package func toDomain() throws -> Announcement {
        guard let category = Announcement.Category(rawValue: category) else { throw DTOMappingError(field: "category") }
        return Announcement(
            id: id, title: title, body: body, category: category,
            publishedAt: publishedAt, isPinned: pinned, relatedEventId: relatedEventId
        )
    }
}
