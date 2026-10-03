import SwiftUI

/// A vehicle registration styled as a licence plate: black on white in both color schemes.
public struct PlateChip: View {
    private let plate: String

    public init(_ plate: String) {
        self.plate = plate
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoloRadius.chip, style: .continuous)
        Text(plate)
            .font(PoloFont.plate)
            .foregroundStyle(.black)
            .padding(.horizontal, PoloSpacing.m)
            .padding(.vertical, PoloSpacing.xs)
            .background {
                shape.fill(.white).strokeBorder(.black, lineWidth: 2)
            }
            .accessibilityLabel("Licence plate \(plate)")
    }
}

#Preview("Light") {
    PlateChip("CA 123-456")
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
}

#Preview("Dark") {
    PlateChip("CA 123-456")
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
        .preferredColorScheme(.dark)
}
