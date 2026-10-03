import PoloDesign
import SwiftUI

/// Placeholder until the pass, schedule and updates screens arrive (features 8–12).
struct HomeView: View {
    let onSignOut: () async -> Void
    /// DEBUG only: publishes a new consent policy version on the mock server.
    let onPublishNewPolicy: (() async -> Void)?

    @State private var isConfirmingSignOut = false

    var body: some View {
        NavigationStack {
            VStack(spacing: PoloSpacing.l) {
                Image(systemName: "figure.equestrian.sports")
                    .font(.system(size: 56))
                    .foregroundStyle(PoloColor.primary)
                    .accessibilityHidden(true)
                Text("Welcome to the club")
                    .font(PoloFont.title)
                Text("Your pass, schedule and club updates will appear here.")
                    .font(PoloFont.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let onPublishNewPolicy {
                    Menu {
                        Button("Publish new privacy notice", systemImage: "doc.badge.plus") {
                            Task { await onPublishNewPolicy() }
                        }
                    } label: {
                        Label("Demo", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.poloSecondary)
                    .padding(.top, PoloSpacing.l)
                }
            }
            .padding(PoloSpacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PoloColor.surface)
            .navigationTitle("PoloClub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign out") { isConfirmingSignOut = true }
                }
            }
            .confirmationDialog("Sign out?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await onSignOut() } }
            } message: {
                Text("Signing in again needs a connection.")
            }
        }
    }
}

#Preview {
    HomeView(onSignOut: {}, onPublishNewPolicy: {})
}
