//
//  PoloGuardApp.swift
//  PoloGuard
//
//  Created by Anton Chuev on 03.10.2026.
//

import PoloDesign
import SwiftUI

@main
struct PoloGuardApp: App {
    @State private var coordinator: AppCoordinator

    init() {
        do {
            _coordinator = State(initialValue: AppCoordinator(container: try AppContainer()))
        } catch {
            // Only the on-device store can fail here; without it the gate can't record scans, so there's no safe degraded mode.
            fatalError("PoloGuard couldn't open its local store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: coordinator)
                .tint(PoloColor.primary)
        }
    }
}
