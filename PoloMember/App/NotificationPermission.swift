import PoloDomain
import UserNotifications

/// The system notification center behind a seam.
protocol NotificationAuthorizer {
    func requestAuthorization() async
    func removeDeliveredNotifications()
}

struct SystemNotificationAuthorizer: NotificationAuthorizer {
    func requestAuthorization() async {
        // The answer isn't needed: iOS remembers it and only prompts while it's undetermined; a denial means no banners.
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func removeDeliveredNotifications() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}

/// POPIA: club notifications are a consent purpose of their own, so only a member who granted `clubUpdates` is asked.
struct NotificationPermission {
    let authorizer: any NotificationAuthorizer

    func requestIfConsented(_ consent: ConsentRecord?) async {
        guard Self.allowsClubUpdates(consent) else { return }
        await authorizer.requestAuthorization()
    }

    /// A consent change or sign-out: without the purpose, club notifications already on the device are removed.
    /// The club stops sending them; the iOS permission itself can only be changed in Settings.
    func consentDidChange(_ consent: ConsentRecord?) {
        guard !Self.allowsClubUpdates(consent) else { return }
        authorizer.removeDeliveredNotifications()
    }

    static func allowsClubUpdates(_ consent: ConsentRecord?) -> Bool {
        consent?.grantedPurposes.contains(.clubUpdates) == true
    }
}
