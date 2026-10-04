import SwiftUI

/// The signed-in shell. Schedule and Updates tabs arrive with features 10–11.
struct MainTabView: View {
    let passViewModel: PassViewModel
    let actions: MemberMenuActions

    var body: some View {
        TabView {
            PassView(viewModel: passViewModel, actions: actions)
                .tabItem { Label("Pass", systemImage: "qrcode") }
        }
    }
}
