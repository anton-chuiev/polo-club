import SwiftUI

/// The signed-in shell. The selected tab lives in `HomeRouter`, so deep links can switch it.
struct MainTabView: View {
    let passViewModel: PassViewModel
    let scheduleViewModel: ScheduleViewModel
    let updatesViewModel: UpdatesViewModel
    let guestsViewModel: GuestsViewModel
    let makePrivacyViewModel: () -> PrivacyViewModel
    @Bindable var router: HomeRouter
    let actions: MemberMenuActions

    var body: some View {
        TabView(selection: $router.selectedTab) {
            PassView(viewModel: passViewModel, actions: actions)
                .tabItem { Label("Pass", systemImage: "qrcode") }
                .tag(HomeRouter.Tab.pass)
            ScheduleView(viewModel: scheduleViewModel, actions: actions)
                .tabItem { Label("Schedule", systemImage: "calendar") }
                .tag(HomeRouter.Tab.schedule)
            UpdatesView(viewModel: updatesViewModel, router: router, actions: actions)
                .tabItem { Label("Updates", systemImage: "megaphone") }
                .tag(HomeRouter.Tab.updates)
                .badge(updatesViewModel.unreadCount)
            GuestsView(viewModel: guestsViewModel, actions: actions)
                .tabItem { Label("Guests", systemImage: "person.2") }
                .tag(HomeRouter.Tab.guests)
        }
        // Tabs load lazily: without this the badge stays empty until the member opens Updates.
        .task { await updatesViewModel.refresh() }
        .sheet(isPresented: $router.isPrivacyPresented) {
            PrivacyView(viewModel: makePrivacyViewModel())
        }
    }
}
