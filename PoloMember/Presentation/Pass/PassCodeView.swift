import PoloDesign
import SwiftUI

/// The rotating QR the guard scans, with a ring counting down to the next code.
struct PassCodeView: View {
    let image: CGImage?
    let secondsRemaining: TimeInterval
    let windowLength: TimeInterval

    var body: some View {
        VStack(spacing: PoloSpacing.m) {
            Group {
                if let image {
                    Image(image, scale: 1, label: Text("Pass QR code"))
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .accessibilityIdentifier("pass.qr")
                } else {
                    ContentUnavailableView(
                        "Code unavailable",
                        systemImage: "qrcode",
                        description: Text("Pull down to set your pass up on this phone again.")
                    )
                }
            }
            .padding(PoloSpacing.l)
            // QR codes need a light quiet zone to scan, in dark mode too.
            .background(.white, in: RoundedRectangle(cornerRadius: PoloRadius.card))
            .frame(maxWidth: 320)

            if image != nil {
                countdown
            }
        }
    }

    private var countdown: some View {
        HStack(spacing: PoloSpacing.s) {
            ZStack {
                Circle().stroke(PoloColor.primary.opacity(0.2), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: secondsRemaining / windowLength)
                    .stroke(PoloColor.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: secondsRemaining)
            }
            .frame(width: 20, height: 20)
            Text("New code in \(Int(secondsRemaining.rounded(.up))) s")
                .font(PoloFont.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
