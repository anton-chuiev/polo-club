import AVFoundation
import PoloDesign
import SwiftUI
import VisionKit

/// Picks the best available scanner: VisionKit's `DataScannerViewController`, else an AVFoundation
/// capture session; explains when there's no camera or no permission.
struct QRScannerView: View {
    let isActive: Bool
    let onScan: (String) -> Void

    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.openURL) private var openURL

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .task {
                guard access == .notDetermined else { return }
                _ = await AVCaptureDevice.requestAccess(for: .video)
                access = AVCaptureDevice.authorizationStatus(for: .video)
            }
    }

    @ViewBuilder
    private var content: some View {
        if AVCaptureDevice.default(for: .video) == nil {
            unavailable("No camera", message: "This device has no camera. Use Simulate scan.", systemImage: "camera.metering.unknown")
        } else {
            switch access {
            case .authorized:
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    DataScannerView(isActive: isActive, onScan: onScan)
                } else {
                    CaptureScannerView(isActive: isActive, onScan: onScan)
                }
            case .denied, .restricted:
                permissionDenied
            default:
                ProgressView().tint(.white)
            }
        }
    }

    private var permissionDenied: some View {
        VStack(spacing: PoloSpacing.l) {
            unavailable(
                "Camera access is off",
                message: "PoloGuard needs the camera to scan passes. Turn it on in Settings.",
                systemImage: "camera.fill"
            )
            .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.poloPrimary)
            .padding(.horizontal, PoloSpacing.xl)
        }
    }

    private func unavailable(_ title: String, message: String, systemImage: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
            .foregroundStyle(.white)
    }
}
