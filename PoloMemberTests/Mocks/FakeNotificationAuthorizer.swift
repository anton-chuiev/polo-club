@testable import PoloMember

/// Counts permission prompts and removals instead of touching the system notification center.
final class FakeNotificationAuthorizer: NotificationAuthorizer {
    private(set) var requestCount = 0
    private(set) var removeDeliveredCount = 0

    func requestAuthorization() async {
        requestCount += 1
    }

    func removeDeliveredNotifications() {
        removeDeliveredCount += 1
    }
}
