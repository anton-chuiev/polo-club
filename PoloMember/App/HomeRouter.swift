import Foundation
import Observation

/// The signed-in shell's navigation state: the selected tab and the Updates stack.
/// A link that arrives before Home is on screen (signed out, consent pending, cold start) waits here until it is.
@Observable
final class HomeRouter {
    enum Tab: Hashable {
        case pass
        case schedule
        case updates
        case guests
    }

    var selectedTab = Tab.pass
    /// Announcement ids pushed on the Updates tab.
    var updatesPath: [UUID] = []
    /// The Privacy sheet, opened from the More menu on any tab.
    var isPrivacyPresented = false
    private(set) var pendingLink: DeepLink?
    private var isHomeShown = false

    func handle(_ link: DeepLink) {
        guard isHomeShown else {
            pendingLink = link
            return
        }
        open(link)
    }

    func homeDidAppear() {
        isHomeShown = true
        guard let link = pendingLink else { return }
        pendingLink = nil
        open(link)
    }

    /// Home gave way to another screen (e.g. a new consent version); a link arriving now waits for it to return.
    func homeDidDisappear() {
        isHomeShown = false
    }

    /// Sign-out: the next member starts on the Pass tab, and a link meant for the previous one is dropped.
    func reset() {
        pendingLink = nil
        isHomeShown = false
        selectedTab = .pass
        updatesPath = []
        isPrivacyPresented = false
    }

    private func open(_ link: DeepLink) {
        switch link {
        case .pass:
            selectedTab = .pass
        case .schedule:
            selectedTab = .schedule
        case .updates:
            selectedTab = .updates
            updatesPath = []
        case .announcement(let id):
            selectedTab = .updates
            updatesPath = [id]
        }
    }
}
