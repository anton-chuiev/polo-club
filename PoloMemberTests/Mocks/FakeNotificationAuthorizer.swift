@testable import PoloMember

/// Counts permission prompts instead of showing the system one.
final class FakeNotificationAuthorizer: NotificationAuthorizer {
    private(set) var requestCount = 0

    func requestAuthorization() async {
        requestCount += 1
    }
}
