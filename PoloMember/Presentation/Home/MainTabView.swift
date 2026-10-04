import SwiftUI

/// The signed-in shell. The Updates tab arrives with feature 11.
struct MainTabView: View {
    let passViewModel: PassViewModel
    let scheduleViewModel: ScheduleViewModel
    let actions: MemberMenuActions

    var body: some View {
        TabView {
            PassView(viewModel: passViewModel, actions: actions)
                .tabItem { Label("Pass", systemImage: "qrcode") }
            ScheduleView(viewModel: scheduleViewModel, actions: actions)
                .tabItem { Label("Schedule", systemImage: "calendar") }
        }
    }
}
