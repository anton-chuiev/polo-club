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
                HomeView(onSignOut: { await coordinator.signOut() }, onPublishNewPolicy: publishNewPolicy)
            }
        }
        .task(id: coordinator.route) {
            await coordinator.routeDidChange()
        }
    }

    private var publishNewPolicy: (() async -> Void)? {
        #if DEBUG
        { await coordinator.publishNewConsentPolicy() }
        #else
        nil
        #endif
    }
}
