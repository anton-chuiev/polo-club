import PoloDomain
import UserNotifications

/// The system permission prompt behind a seam.
protocol NotificationAuthorizer {
    func requestAuthorization() async
}

struct SystemNotificationAuthorizer: NotificationAuthorizer {
    func requestAuthorization() async {
        // The answer isn't needed: iOS remembers it and only prompts while it's undetermined; a denial means no banners.
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }
}

/// POPIA: club notifications are a consent purpose of their own, so only a member who granted `clubUpdates` is asked.
struct NotificationPermission {
    let authorizer: any NotificationAuthorizer

    func requestIfConsented(_ consent: ConsentRecord?) async {
        guard consent?.grantedPurposes.contains(.clubUpdates) == true else { return }
        await authorizer.requestAuthorization()
    }
}
