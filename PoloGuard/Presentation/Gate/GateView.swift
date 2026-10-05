import PoloDesign
import PoloDomain
import SwiftUI

struct GateView: View {
    @State private var viewModel: GateViewModel
    @State private var syncStatus: SyncStatusViewModel
    @State private var isConfirmingSignOut = false
    @State private var isShowingScanLog = false
    private let makeScanLogViewModel: () -> ScanLogViewModel
    private let onSignOut: () async -> Void
    private let demo: DemoControls?

    init(
        viewModel: GateViewModel,
        syncStatus: SyncStatusViewModel,
        makeScanLogViewModel: @escaping () -> ScanLogViewModel,
        onSignOut: @escaping () async -> Void,
        demo: DemoControls?
    ) {
        _viewModel = State(initialValue: viewModel)
        _syncStatus = State(initialValue: syncStatus)
        self.makeScanLogViewModel = makeScanLogViewModel
        self.onSignOut = onSignOut
        self.demo = demo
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
        .task { await syncStatus.run() }
        .sheet(isPresented: $isShowingScanLog) {
            ScanLogView(viewModel: makeScanLogViewModel())
        }
    }

    private static func feedback(for state: GateViewModel.State) -> SensoryFeedback? {
        switch state {
        case .decided(let verdict, _):
            if case .allow = verdict.decision { .success } else { .error }
        case .cannotVerify: .error
        case .scanning, .verifying: nil
        }
    }

    private var scanner: some View {
        NavigationStack {
            QRScannerView(isActive: viewModel.isScanning && !isShowingScanLog) { payload in
                Task { await viewModel.handleScan(payload) }
            }
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) { syncBanner }
            .overlay(alignment: .bottom) { bottomBar }
            .navigationTitle(viewModel.gateId)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Scan log", systemImage: "list.bullet.rectangle") { isShowingScanLog = true }
                        .accessibilityIdentifier("gate.scanLog")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign out") { isConfirmingSignOut = true }
                        .accessibilityIdentifier("gate.signOut")
                        // Signing in needs the network, so an accidental sign-out while offline would stop the gate scanning.
                        .confirmationDialog("Sign out of \(viewModel.gateId)?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                            Button("Sign out", role: .destructive) { Task { await onSignOut() } }
                        } message: {
                            Text("Signing in again needs a connection.")
                        }
                }
            }
        }
        // The camera feed behind the banner and controls is always dark; in light mode their dark text was unreadable
        // on the iOS 17–18 material.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var syncBanner: some View {
        if let status = syncStatus.status {
            SyncBanner(content: SyncBannerContent(status))
                .padding(.horizontal, PoloSpacing.l)
                .padding(.top, PoloSpacing.s)
        }
    }

    private var bottomBar: some View {
        GlassCard {
            VStack(spacing: PoloSpacing.m) {
                if viewModel.state == .verifying {
                    ProgressView("Checking pass…")
                } else {
                    Text("Point the camera at the pass QR code")
                        .font(PoloFont.headline)
                }
                if let demo {
                    DemoMenu(demo: demo, canScan: viewModel.isScanning) { payload in
                        Task { await viewModel.handleScan(payload) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(PoloSpacing.l)
    }
}
