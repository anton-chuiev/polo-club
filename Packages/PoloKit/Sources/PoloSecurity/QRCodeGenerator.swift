import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Renders a string as a QR code. Keep one instance around — `CIContext` is expensive to create.
public struct QRCodeGenerator {
    private let context = CIContext()

    public init() {}

    /// - Parameter scale: pixels per QR module; output is crisp (no interpolation) at any scale.
    public func cgImage(for string: String, scale: CGFloat = 10) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        // "M" recovers ~15% damage: a good balance between density and glare/scratch tolerance on a phone screen.
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
            return nil
        }
        return context.createCGImage(output, from: output.extent)
    }
}
