import Foundation
import PoloDesign
import PoloMockServer
import SwiftUI

/// DEBUG-only source of simulated pass codes — the simulator has no camera.
struct DemoScans {
    let generator: DemoScanGenerator

    func payload(for scenario: DemoScanGenerator.Scenario) -> String? {
        try? generator.payload(for: scenario, at: .now)
    }
}

/// Feeds a generated code into the same pipeline as a camera scan.
struct SimulateScanMenu: View {
    let demoScans: DemoScans
    let onScan: (String) -> Void

    var body: some View {
        Menu {
            ForEach(DemoScanGenerator.Scenario.allCases) { scenario in
                Button(scenario.title) {
                    if let payload = demoScans.payload(for: scenario) {
                        onScan(payload)
                    }
                }
            }
        } label: {
            Label("Simulate scan", systemImage: "qrcode.viewfinder")
        }
        .buttonStyle(.poloSecondary)
    }
}

private extension DemoScanGenerator.Scenario {
    var title: String {
        switch self {
        case .valid: "Valid member pass"
        case .screenshot: "Screenshot (old code)"
        case .forgedIssuer: "Forged pass"
        case .otherDevice: "Copied to another phone"
        case .revoked: "Revoked pass"
        case .expired: "Expired pass"
        }
    }
}
