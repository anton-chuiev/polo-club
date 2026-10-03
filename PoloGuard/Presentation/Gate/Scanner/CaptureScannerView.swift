import AVFoundation
import SwiftUI

/// AVFoundation fallback for devices where VisionKit's scanner isn't available.
struct CaptureScannerView: UIViewRepresentable {
    let isActive: Bool
    let onScan: (String) -> Void

    func makeUIView(context: Context) -> CapturePreviewView {
        CapturePreviewView()
    }

    func updateUIView(_ view: CapturePreviewView, context: Context) {
        view.onScan = onScan
        view.setRunning(isActive)
    }

    static func dismantleUIView(_ view: CapturePreviewView, coordinator: ()) {
        view.setRunning(false)
    }
}

final class CapturePreviewView: UIView, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?
    private let capture = CaptureSessionController()

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // `layerClass` guarantees the layer type.
        let previewLayer = layer as? AVCaptureVideoPreviewLayer
        previewLayer?.session = capture.session
        previewLayer?.videoGravity = .resizeAspectFill
        capture.configure(metadataDelegate: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func setRunning(_ isRunning: Bool) {
        capture.setRunning(isRunning)
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        let payload = metadataObjects.lazy
            .compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
            .first
        guard let payload else { return }
        // The delegate is registered on the main queue.
        MainActor.assumeIsolated { onScan?(payload) }
    }
}

/// `AVCaptureSession` isn't `Sendable`. It's configured once on the main thread before it runs, then
/// started and stopped only on `queue` — `startRunning()` blocks, so it must stay off the main thread.
private nonisolated final class CaptureSessionController: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.poloclub.pologuard.capture")

    func configure(metadataDelegate: any AVCaptureMetadataOutputObjectsDelegate) {
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input)
        else { return }
        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        session.addInput(input)
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(metadataDelegate, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        session.commitConfiguration()
    }

    func setRunning(_ isRunning: Bool) {
        queue.async {
            if isRunning, !self.session.isRunning {
                self.session.startRunning()
            } else if !isRunning, self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
}
