//
//  ContentView.swift
//  PoloGuard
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
            case .gate(let gateId):
                GateView(
                    viewModel: coordinator.makeGateViewModel(gateId: gateId),
                    syncStatus: coordinator.makeSyncStatusViewModel(),
                    makeScanLogViewModel: coordinator.makeScanLogViewModel,
                    onSignOut: { await coordinator.signOut() },
                    demo: demoControls
                )
            }
        }
        .task(id: coordinator.route) {
            await coordinator.routeDidChange()
        }
    }

    private var demoControls: DemoControls? {
        #if DEBUG
        coordinator.demoControls
        #else
        nil
        #endif
    }
}
