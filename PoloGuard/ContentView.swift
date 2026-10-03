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
                    onSignOut: { await coordinator.signOut() },
                    demoScans: demoScans
                )
            }
        }
        .task(id: coordinator.route) {
            await coordinator.routeDidChange()
        }
    }

    private var demoScans: DemoScans? {
        #if DEBUG
        DemoScans(generator: coordinator.demoScans)
        #else
        nil
        #endif
    }
}
