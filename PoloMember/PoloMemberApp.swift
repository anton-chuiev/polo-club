//
//  PoloMemberApp.swift
//  PoloMember
//
//  Created by Anton Chuev on 03.10.2026.
//

import PoloDesign
import SwiftUI

@main
struct PoloMemberApp: App {
    /// Owns the coordinator: notification taps arrive through the delegate.
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            ContentView(coordinator: appDelegate.coordinator)
                // Club green for tabs, toolbar items and links instead of the system blue.
                .tint(PoloColor.primary)
        }
    }
}
