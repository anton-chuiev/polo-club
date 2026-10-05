import SwiftUI

/// Brass "GUEST" capsule marking a guest pass — on the sponsor's guest card and on the guard's ALLOW screen,
/// so both read it the same way. Sized like `StatusChip`, which it sits next to.
public struct GuestBadge: View {
    public init() {}

    public var body: some View {
        Label("GUEST", systemImage: "person.badge.plus")
            .font(PoloFont.caption.weight(.bold))
            .foregroundStyle(PoloColor.onAccent)
            .padding(.horizontal, PoloSpacing.m)
            .padding(.vertical, PoloSpacing.xs + PoloSpacing.xxs)
            .background(PoloColor.accent, in: Capsule())
            .accessibilityLabel("Guest pass")
    }
}

#Preview("Light") {
    GuestBadge()
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
}

#Preview("Dark") {
    GuestBadge()
        .padding(PoloSpacing.xl)
        .background(PoloColor.surface)
        .preferredColorScheme(.dark)
}
