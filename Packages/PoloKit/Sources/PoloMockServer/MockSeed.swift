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
    /// The club schedule, past events included — the server filters them out per request.
    public var events: [ClubEvent]
    /// The Updates feed, in any order — the server sorts it per request.
    public var announcements: [Announcement]

    public init(
        members: [Member],
        phones: [String: UUID],
        passes: [Pass],
        guardPins: [String: String],
        revokedPassIds: [UUID] = [],
        consentPolicy: ConsentPolicy,
        events: [ClubEvent] = [],
        announcements: [Announcement] = []
    ) {
        self.members = members
        self.phones = phones
        self.passes = passes
        self.guardPins = guardPins
        self.revokedPassIds = revokedPassIds
        self.consentPolicy = consentPolicy
        self.events = events
        self.announcements = announcements
    }

    public static let demo: MockSeed = {
        do {
            // Event dates are relative to the day the demo starts, so there are always upcoming events;
            // announcement dates likewise, so the feed always reads "35 min ago", "3 h ago", …
            return try loadFixtures(today: Date())
        } catch {
            // The fixtures ship inside this module; failing to read them is a build defect, not a runtime state.
            preconditionFailure("Mock server fixtures are missing or malformed: \(error)")
        }
    }()

    static func loadFixtures(today: Date) throws -> MockSeed {
        let members = try fixture([MemberFixture].self, named: "members")
        let passes = try fixture([PassFixture].self, named: "passes")
        let guards = try fixture([GuardFixture].self, named: "guards")
        let consentPolicy = try fixture(ConsentPolicyDTO.self, named: "consent-policy")
        let events = try fixture([EventFixture].self, named: "events")
        let announcements = try fixture([AnnouncementFixture].self, named: "announcements")
        return try MockSeed(
            members: members.map { try $0.member.toDomain() },
            phones: Dictionary(uniqueKeysWithValues: members.map { ($0.phone, $0.member.id) }),
            passes: passes.map(\.pass),
            guardPins: Dictionary(uniqueKeysWithValues: guards.map { ($0.gateId, $0.pin) }),
            revokedPassIds: passes.filter { $0.revoked == true }.map(\.id),
            consentPolicy: try consentPolicy.toDomain(),
            events: try events.map { try $0.event(relativeTo: today) },
            announcements: try announcements.map { try $0.announcement(relativeTo: today) }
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

/// An event placed relative to the day the demo starts: `dayOffset` days from today, at `startTime` club time.
private struct EventFixture: Decodable {
    let id: UUID
    let title: String
    let kind: String
    let venue: String
    let dayOffset: Int
    /// `HH:mm`, club time.
    let startTime: String
    let durationMinutes: Int
    let home: ClubEventDTO.TeamDTO?
    let away: ClubEventDTO.TeamDTO?

    func event(relativeTo today: Date) throws -> ClubEvent {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClubEvent.clubTimeZone
        let time = startTime.split(separator: ":").compactMap { Int($0) }
        guard time.count == 2,
              let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: today)),
              let start = calendar.date(bySettingHour: time[0], minute: time[1], second: 0, of: day)
        else { throw CocoaError(.coderInvalidValue) }
        let end = start.addingTimeInterval(TimeInterval(durationMinutes * 60))
        return try ClubEventDTO(id: id, title: title, kind: kind, venue: venue, start: start, end: end, home: home, away: away)
            .toDomain()
    }
}

/// An announcement published `minutesAgo` minutes before the demo starts.
private struct AnnouncementFixture: Decodable {
    let id: UUID
    let title: String
    let body: String
    let category: String
    let minutesAgo: Int
    let pinned: Bool
    let relatedEventId: UUID?

    func announcement(relativeTo now: Date) throws -> Announcement {
        let publishedAt = now.addingTimeInterval(-TimeInterval(minutesAgo * 60))
        return try AnnouncementDTO(
            id: id, title: title, body: body, category: category,
            publishedAt: publishedAt, pinned: pinned, relatedEventId: relatedEventId
        ).toDomain()
    }
}
