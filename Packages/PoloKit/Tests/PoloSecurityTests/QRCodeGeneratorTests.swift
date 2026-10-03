import CoreImage
import Foundation
import Testing
@testable import PoloSecurity

struct QRCodeGeneratorTests {
    @Test("A real pass payload survives encode → render → detect")
    func roundTripsPassPayload() throws {
        let payload = try TokenFixture().qrPayload(for: .fixture())
        let image = try #require(QRCodeGenerator().cgImage(for: payload, scale: 8))

        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let features = detector.features(in: CIImage(cgImage: image)).compactMap { $0 as? CIQRCodeFeature }

        #expect(features.first?.messageString == payload)
    }

    @Test("Scale controls pixels per module")
    func scaleMultipliesSize() throws {
        let generator = QRCodeGenerator()
        let small = try #require(generator.cgImage(for: "polo", scale: 1))
        let large = try #require(generator.cgImage(for: "polo", scale: 10))

        #expect(large.width == small.width * 10)
    }
}
