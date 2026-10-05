import Foundation
import PoloDomain
import Testing
@testable import PoloMember

@MainActor
struct NotificationPermissionTests {
    let authorizer = FakeNotificationAuthorizer()

    func consent(_ purposes: Set<ConsentPurpose>) -> ConsentRecord {
        ConsentRecord(version: 1, grantedPurposes: purposes, recordedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("A member who granted club updates is asked")
    func asksWithClubUpdates() async {
        await NotificationPermission(authorizer: authorizer).requestIfConsented(consent([.accessControl, .clubUpdates]))

        #expect(authorizer.requestCount == 1)
    }

    @Test("Without club updates, or without a consent, nobody is asked", arguments: [
        Set<ConsentPurpose>?.some([.accessControl]),
        nil,
    ])
    func neverAsksWithoutClubUpdates(_ purposes: Set<ConsentPurpose>?) async {
        await NotificationPermission(authorizer: authorizer).requestIfConsented(purposes.map(consent))

        #expect(authorizer.requestCount == 0)
    }

    @Test("Withdrawing club updates, or signing out, removes delivered club notifications", arguments: [
        Set<ConsentPurpose>?.some([.accessControl]),
        nil,
    ])
    func removesDeliveredWithoutClubUpdates(_ purposes: Set<ConsentPurpose>?) {
        NotificationPermission(authorizer: authorizer).consentDidChange(purposes.map(consent))

        #expect(authorizer.removeDeliveredCount == 1)
    }

    @Test("A consent that keeps club updates leaves delivered notifications alone")
    func keepsDeliveredWithClubUpdates() {
        NotificationPermission(authorizer: authorizer).consentDidChange(consent([.accessControl, .clubUpdates]))

        #expect(authorizer.removeDeliveredCount == 0)
    }
}
