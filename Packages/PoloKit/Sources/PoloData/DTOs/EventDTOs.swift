import Foundation
import PoloDomain

package struct ClubEventDTO: Codable, Sendable {
    package struct TeamDTO: Codable, Sendable {
        package let name: String
        package let jerseyColor: String
    }

    package let id: UUID
    package let title: String
    /// `match` or `social`.
    package let kind: String
    package let venue: String
    package let start: Date
    package let end: Date
    /// Present for matches only.
    package let home: TeamDTO?
    package let away: TeamDTO?

    package init(
        id: UUID, title: String, kind: String, venue: String, start: Date, end: Date,
        home: TeamDTO? = nil, away: TeamDTO? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.venue = venue
        self.start = start
        self.end = end
        self.home = home
        self.away = away
    }

    package init(_ event: ClubEvent) {
        id = event.id
        title = event.title
        venue = event.venue
        start = event.start
        end = event.end
        switch event.kind {
        case .match(let home, let away):
            kind = "match"
            self.home = TeamDTO(name: home.name, jerseyColor: home.jerseyColor)
            self.away = TeamDTO(name: away.name, jerseyColor: away.jerseyColor)
        case .social:
            kind = "social"
            home = nil
            away = nil
        }
    }

    package func toDomain() throws -> ClubEvent {
        guard end > start else { throw DTOMappingError(field: "end") }
        return ClubEvent(id: id, title: title, kind: try domainKind(), venue: venue, start: start, end: end)
    }

    private func domainKind() throws -> ClubEvent.Kind {
        switch kind {
        case "social":
            return .social
        case "match":
            guard let home, let away else { throw DTOMappingError(field: "home") }
            return .match(
                home: ClubEvent.Team(name: home.name, jerseyColor: home.jerseyColor),
                away: ClubEvent.Team(name: away.name, jerseyColor: away.jerseyColor)
            )
        default:
            throw DTOMappingError(field: "kind")
        }
    }
}
