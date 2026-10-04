import Foundation

/// A match or a social event on the club's schedule. Named so it doesn't clash with `ScanEvent` or EventKit's `EKEvent`.
public struct ClubEvent: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: Hashable, Codable, Sendable {
        case match(home: Team, away: Team)
        case social
    }

    public struct Team: Hashable, Codable, Sendable {
        public let name: String
        /// `#RRGGBB` — the domain doesn't depend on a UI framework.
        public let jerseyColor: String

        public init(name: String, jerseyColor: String) {
            self.name = name
            self.jerseyColor = jerseyColor
        }
    }

    /// The club's local time: the schedule is shown, and calendar entries are created, in this zone.
    // A fixed IANA identifier that ships with every OS version; it can't be missing.
    public static let clubTimeZone = TimeZone(identifier: "Africa/Johannesburg")!

    public let id: UUID
    public let title: String
    public let kind: Kind
    public let venue: String
    public let start: Date
    public let end: Date

    public init(id: UUID, title: String, kind: Kind, venue: String, start: Date, end: Date) {
        self.id = id
        self.title = title
        self.kind = kind
        self.venue = venue
        self.start = start
        self.end = end
    }
}
