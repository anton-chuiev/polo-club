import Foundation
import Testing
@testable import PoloMember

@MainActor
struct HomeRouterTests {
    let id = UUID()

    func shownRouter() -> HomeRouter {
        let router = HomeRouter()
        router.homeDidAppear()
        return router
    }

    @Test("Tab links select their tab", arguments: [
        (DeepLink.pass, HomeRouter.Tab.pass),
        (.schedule, .schedule),
        (.updates, .updates),
    ])
    func selectsTab(_ link: DeepLink, _ tab: HomeRouter.Tab) {
        let router = shownRouter()
        router.selectedTab = tab == .pass ? .updates : .pass

        router.handle(link)

        #expect(router.selectedTab == tab)
    }

    @Test("An announcement link opens it on the Updates tab, replacing what was open")
    func opensAnnouncement() {
        let router = shownRouter()
        router.updatesPath = [UUID()]

        router.handle(.announcement(id))

        #expect(router.selectedTab == .updates)
        #expect(router.updatesPath == [id])
    }

    @Test("The Updates link goes back to the feed")
    func updatesPopsToFeed() {
        let router = shownRouter()
        router.updatesPath = [id]

        router.handle(.updates)

        #expect(router.updatesPath.isEmpty)
    }

    @Test("A link before Home is shown waits, then opens once Home appears")
    func pendingUntilHome() {
        let router = HomeRouter()

        router.handle(.announcement(id))
        #expect(router.pendingLink == .announcement(id))
        #expect(router.selectedTab == .pass)

        router.homeDidAppear()

        #expect(router.pendingLink == nil)
        #expect(router.selectedTab == .updates)
        #expect(router.updatesPath == [id])
    }

    @Test("While Home is replaced by another screen, a link waits for it to return")
    func pendingWhileAway() {
        let router = shownRouter()
        router.homeDidDisappear()

        router.handle(.schedule)
        #expect(router.selectedTab == .pass)

        router.homeDidAppear()
        #expect(router.selectedTab == .schedule)
    }

    @Test("Sign-out drops a waiting link, so the next member doesn't land on it")
    func resetDropsPending() {
        let router = HomeRouter()
        router.handle(.announcement(id))

        router.reset()
        router.homeDidAppear()

        #expect(router.pendingLink == nil)
        #expect(router.selectedTab == .pass)
        #expect(router.updatesPath.isEmpty)
    }

    @Test("Sign-out returns to the Pass tab with the Updates stack emptied and Privacy closed")
    func resetNavigation() {
        let router = shownRouter()
        router.handle(.announcement(id))
        router.isPrivacyPresented = true

        router.reset()

        #expect(router.selectedTab == .pass)
        #expect(router.updatesPath.isEmpty)
        #expect(!router.isPrivacyPresented)
    }
}
