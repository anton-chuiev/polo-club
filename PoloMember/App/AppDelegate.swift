import UIKit
import UserNotifications

/// Owns the coordinator so notification callbacks — including a tap that cold-launches the app — reach it.
/// The delegate methods stay on the main actor: UIKit calls their completion handlers back on the thread the async
/// method finishes on, and a `nonisolated` method finishes off the main thread — a tap from the background then crashes
/// ("Call must be made on main thread").
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let coordinator = AppCoordinator(container: AppContainer())

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Set before launch finishes, or a tap that launched the app is never delivered.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// In the foreground: show the banner anyway — unless the member withdrew `clubUpdates` — and pick up the new
    /// announcement.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        coordinator.notificationArrived()
        return coordinator.allowsClubNotifications ? [.banner, .list, .sound] : []
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let link = DeepLink(notification: response.notification.request.content.userInfo) else { return }
        coordinator.handle(link)
    }
}
