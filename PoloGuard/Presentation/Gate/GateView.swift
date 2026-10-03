import PoloDesign
import PoloDomain
import SwiftUI

struct GateView: View {
    @State private var viewModel: GateViewModel
    @State private var isConfirmingSignOut = false
    private let onSignOut: () async -> Void
    private let demoScans: DemoScans?

    init(viewModel: GateViewModel, onSignOut: @escaping () async -> Void, demoScans: DemoScans?) {
        _viewModel = State(initialValue: viewModel)
        self.onSignOut = onSignOut
        self.demoScans = demoScans
    }

    var body: some View {
        ZStack {
            scanner
            if let result = ScanResultContent(viewModel.state) {
                ScanResultView(content: result) { viewModel.nextScan() }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: viewModel.state)
        .sensoryFeedback(trigger: viewModel.state) { _, state in
            Self.feedback(for: state)
        }
    }

    private static func feedback(for state: GateViewModel.State) -> SensoryFeedback? {
        switch state {
        case .decided(.allow, _): .success
        case .decided(.deny, _), .revocationListUnavailable: .error
        case .scanning, .verifying: nil
        }
    }

    private var scanner: some View {
        NavigationStack {
            QRScannerView(isActive: viewModel.isScanning) { payload in
                Task { await viewModel.handleScan(payload) }
            }
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .bottom) { bottomBar }
            .navigationTitle(viewModel.gateId)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign out") { isConfirmingSignOut = true }
                }
            }
            // Signing in needs the network, so an accidental sign-out while offline would stop the gate scanning.
            .confirmationDialog("Sign out of \(viewModel.gateId)?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await onSignOut() } }
            } message: {
                Text("Signing in again needs a connection.")
            }
        }
    }

    private var bottomBar: some View {
        GlassCard {
            bottomBarContent
        }
        .padding(PoloSpacing.l)
    }

    private var bottomBarContent: some View {
        VStack(spacing: PoloSpacing.m) {
            if viewModel.state == .verifying {
                ProgressView("Checking pass…")
            } else {
                Text("Point the camera at the pass QR code")
                    .font(PoloFont.headline)
            }
            if let demoScans {
                SimulateScanMenu(demoScans: demoScans) { payload in
                    Task { await viewModel.handleScan(payload) }
                }
                .disabled(!viewModel.isScanning)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
