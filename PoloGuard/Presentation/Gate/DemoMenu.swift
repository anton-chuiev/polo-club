import Foundation
import PoloDesign
import PoloMockServer
import SwiftUI

/// DEBUG-only demo knobs: simulated pass codes (the simulator has no camera) and the mock server's
/// offline switch (the in-process server ignores the device's real connectivity).
struct DemoControls {
    let generator: DemoScanGenerator
    let isServerOffline: () async -> Bool
    /// Also runs a sync, so the banner shows the new state at once.
    let setServerOffline: (Bool) async -> Void

    func payload(for scenario: DemoScanGenerator.Scenario) -> String? {
        try? generator.payload(for: scenario, at: .now)
    }
}

struct DemoMenu: View {
    let demo: DemoControls
    let canScan: Bool
    /// Feeds a generated code into the same pipeline as a camera scan.
    let onScan: (String) -> Void

    @State private var isServerOffline = false

    var body: some View {
        Menu {
            Section("Simulate scan") {
                ForEach(DemoScanGenerator.Scenario.allCases) { scenario in
                    Button(scenario.title) {
                        if let payload = demo.payload(for: scenario) {
                            onScan(payload)
                        }
                    }
                    .disabled(!canScan)
                }
            }
            Toggle("Server offline", systemImage: "wifi.slash", isOn: offlineBinding)
        } label: {
            Label("Demo", systemImage: "wand.and.stars")
        }
        .buttonStyle(.poloSecondary)
        .accessibilityIdentifier("gate.demoMenu")
        // The server outlives this view (sign-out and back in), so its state is read, not assumed.
        .task { isServerOffline = await demo.isServerOffline() }
    }

    private var offlineBinding: Binding<Bool> {
        Binding {
            isServerOffline
        } set: { isOffline in
            isServerOffline = isOffline
            Task { await demo.setServerOffline(isOffline) }
        }
    }
}

private extension DemoScanGenerator.Scenario {
    var title: String {
        switch self {
        case .valid: "Valid member pass"
        case .guest: "Guest pass (today)"
        case .screenshot: "Screenshot (old code)"
        case .forgedIssuer: "Forged pass"
        case .otherDevice: "Copied to another phone"
        case .revoked: "Revoked pass"
        case .expired: "Expired pass"
        }
    }
}
