import Foundation
import Testing
@testable import PoloMember

struct DeepLinkTests {
    static let announcementId = UUID(uuidString: "A77E0000-0011-4C5D-8E9F-000000000001")!

    @Test("Each poloclub:// route maps to its link", arguments: [
        ("poloclub://pass", DeepLink.pass),
        ("poloclub://schedule", .schedule),
        ("poloclub://updates", .updates),
        ("poloclub://updates/", .updates),
        ("poloclub://updates/A77E0000-0011-4C5D-8E9F-000000000001", .announcement(announcementId)),
        ("POLOCLUB://Updates/a77e0000-0011-4c5d-8e9f-000000000001", .announcement(announcementId)),
    ])
    func parsesURL(_ string: String, _ expected: DeepLink) throws {
        let url = try #require(URL(string: string))

        #expect(DeepLink(url: url) == expected)
    }

    @Test("Unknown schemes, hosts and paths are ignored", arguments: [
        "https://poloclub.test/pass",
        "poloclub://guests",
        "poloclub://pass/extra",
        "poloclub://updates/not-a-uuid",
        "poloclub://updates/A77E0000-0011-4C5D-8E9F-000000000001/comments",
        "poloclub:pass",
    ])
    func ignoresUnknownURL(_ string: String) throws {
        let url = try #require(URL(string: string))

        #expect(DeepLink(url: url) == nil)
    }

    @Test("A push payload's deepLink key opens its route")
    func parsesPayload() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Urgent"]],
            "deepLink": "poloclub://updates/A77E0000-0011-4C5D-8E9F-000000000001",
        ]

        #expect(DeepLink(notification: userInfo) == .announcement(Self.announcementId))
    }

    @Test("A payload without a usable deepLink is ignored", arguments: [
        [:],
        ["deepLink": 42],
        ["deepLink": "poloclub://nowhere"],
        ["deepLink": ""],
    ] as [[String: any Sendable]])
    func ignoresMalformedPayload(_ userInfo: [String: any Sendable]) {
        #expect(DeepLink(notification: userInfo) == nil)
    }
}
