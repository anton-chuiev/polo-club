//
//  ContentView.swift
//  PoloMember
//
//  Created by Anton Chuev on 03.10.2026.
//

import SwiftUI

/// Root view: shows the screen for the coordinator's current route.
struct ContentView: View {
    let coordinator: AppCoordinator

    var body: some View {
        Group {
            switch coordinator.route {
            case .signIn:
                SignInView(viewModel: coordinator.makeSignInViewModel())
            case .consent:
                ConsentView(viewModel: coordinator.makeConsentViewModel()) { await coordinator.signOut() }
            case .home:
                MainTabView(
                    passViewModel: coordinator.makePassViewModel(),
                    scheduleViewModel: coordinator.makeScheduleViewModel(),
                    updatesViewModel: coordinator.updatesViewModel(),
                    guestsViewModel: coordinator.makeGuestsViewModel(),
                    makePrivacyViewModel: coordinator.makePrivacyViewModel,
                    router: coordinator.router,
                    actions: menuActions
                )
            }
        }
        .task(id: coordinator.route) {
            await coordinator.routeDidChange()
        }
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            coordinator.handle(link)
        }
    }

    private var menuActions: MemberMenuActions {
        #if DEBUG
        MemberMenuActions(
            signOut: { await coordinator.signOut() },
            openPrivacy: { coordinator.router.isPrivacyPresented = true },
            publishNewPolicy: { await coordinator.publishNewConsentPolicy() },
            revokePass: { await coordinator.revokePass($0) }
        )
        #else
        MemberMenuActions(
            signOut: { await coordinator.signOut() },
            openPrivacy: { coordinator.router.isPrivacyPresented = true },
            publishNewPolicy: nil,
            revokePass: nil
        )
        #endif
    }
}
