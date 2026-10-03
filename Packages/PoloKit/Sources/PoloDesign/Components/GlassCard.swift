import SwiftUI

/// A rounded container on Liquid Glass (iOS 26) or a translucent material (iOS 17–18).
public struct GlassCard<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = PoloSpacing.l, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .glassBackground(in: RoundedRectangle(cornerRadius: PoloRadius.card, style: .continuous))
    }
}

extension View {
    /// Liquid Glass where available, otherwise `.ultraThinMaterial` with a hairline edge
    /// so the card still separates from busy backgrounds.
    @ViewBuilder
    func glassBackground(in shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background {
                shape.fill(.ultraThinMaterial).stroke(.white.opacity(0.2), lineWidth: 0.5)
            }
        }
    }
}

#Preview("Light") {
    GlassCardPreview()
}

#Preview("Dark") {
    GlassCardPreview()
        .preferredColorScheme(.dark)
}

private struct GlassCardPreview: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [PoloColor.primary, PoloColor.accent],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            GlassCard {
                VStack(alignment: .leading, spacing: PoloSpacing.s) {
                    Text("Full Member").font(PoloFont.title)
                    Text("Season 2026 · Valid until 31 Mar 2027").font(PoloFont.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(PoloSpacing.xl)
        }
    }
}
