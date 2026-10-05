import SwiftUI

/// The standard iOS "more" menu: privacy and sign-out for everyone, plus a Demo section in DEBUG builds.
/// A system `ellipsis.circle` reads as a menu at a glance, unlike the custom symbol dropped in feature 7.
struct MoreMenu: View {
    let onPrivacy: () -> Void
    let onSignOut: () async -> Void
    /// Empty in release builds.
    var demoItems: [DemoItem] = []

    struct DemoItem: Identifiable {
        let title: String
        let systemImage: String
        let action: () async -> Void

        var id: String { title }
    }

    @State private var isConfirmingSignOut = false

    var body: some View {
        Menu {
            Button("Privacy", systemImage: "hand.raised", action: onPrivacy)
            Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                isConfirmingSignOut = true
            }
            .accessibilityIdentifier("more.signOut")
            if !demoItems.isEmpty {
                Section("Demo") {
                    ForEach(demoItems) { item in
                        Button(item.title, systemImage: item.systemImage) {
                            Task { await item.action() }
                        }
                    }
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("more.menu")
        .confirmationDialog("Sign out?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await onSignOut() } }
        } message: {
            Text("Signing in again needs a connection.")
        }
    }
}
