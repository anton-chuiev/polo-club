//
//  PoloMemberApp.swift
//  PoloMember
//
//  Created by Anton Chuev on 03.10.2026.
//

import SwiftUI

@main
struct PoloMemberApp: App {
    /// Owns the coordinator: notification taps arrive through the delegate.
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: appDelegate.coordinator)
        }
    }
}
