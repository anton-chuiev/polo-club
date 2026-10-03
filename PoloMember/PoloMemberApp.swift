//
//  PoloMemberApp.swift
//  PoloMember
//
//  Created by Anton Chuev on 03.10.2026.
//

import SwiftUI

@main
struct PoloMemberApp: App {
    @State private var coordinator = AppCoordinator(container: AppContainer())

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: coordinator)
        }
    }
}
