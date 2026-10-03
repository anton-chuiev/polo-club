import SwiftUI

/// Club logo placeholder: "PC" in a serif face inside a brass ring.
public struct Monogram: View {
    private let size: CGFloat

    public init(size: CGFloat = 72) {
        self.size = size
    }

    public var body: some View {
        Text("PC")
            .font(.system(size: size * 0.4, weight: .semibold, design: .serif))
            .foregroundStyle(PoloColor.onPrimary)
            .frame(width: size, height: size)
            .background {
                Circle().fill(PoloColor.primary).strokeBorder(PoloColor.accent, lineWidth: max(2, size * 0.04))
            }
            .accessibilityLabel("Polo Club")
    }
}

#Preview("Light") {
    Monogram()
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
}

#Preview("Dark") {
    Monogram()
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
        .preferredColorScheme(.dark)
}
