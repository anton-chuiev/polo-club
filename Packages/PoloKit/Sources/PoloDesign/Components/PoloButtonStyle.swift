import SwiftUI

/// Full-width club button. `.large` is for the guard app's primary actions ("Next scan").
public struct PoloButtonStyle: ButtonStyle {
    public enum Kind: Sendable {
        case primary
        case secondary
    }

    public enum Size: Sendable {
        case regular
        case large
    }

    private let kind: Kind
    private let size: Size

    public init(_ kind: Kind, size: Size = .regular) {
        self.kind = kind
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        StyledButton(configuration: configuration, kind: kind, size: size)
    }
}

public extension ButtonStyle where Self == PoloButtonStyle {
    static var poloPrimary: PoloButtonStyle { PoloButtonStyle(.primary) }
    static var poloSecondary: PoloButtonStyle { PoloButtonStyle(.secondary) }
}

/// A view (not inline in `makeBody`) so it can read `isEnabled` from the environment.
private struct StyledButton: View {
    let configuration: ButtonStyleConfiguration
    let kind: PoloButtonStyle.Kind
    let size: PoloButtonStyle.Size

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoloRadius.button, style: .continuous)
        configuration.label
            .font(size == .large ? PoloFont.title : PoloFont.headline)
            .foregroundStyle(kind == .primary ? PoloColor.onPrimary : PoloColor.primary)
            .frame(maxWidth: .infinity, minHeight: size == .large ? PoloTapTarget.large : PoloTapTarget.regular)
            .padding(.horizontal, PoloSpacing.l)
            .background {
                switch kind {
                case .primary:
                    shape.fill(PoloColor.primary)
                case .secondary:
                    shape.strokeBorder(PoloColor.primary, lineWidth: 1.5)
                }
            }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview("Light") {
    ButtonsPreview()
}

#Preview("Dark") {
    ButtonsPreview()
        .preferredColorScheme(.dark)
}

private struct ButtonsPreview: View {
    var body: some View {
        VStack(spacing: PoloSpacing.m) {
            Button("I agree") {}.buttonStyle(.poloPrimary)
            Button("Sponsor a guest") {}.buttonStyle(.poloSecondary)
            Button("I agree") {}.buttonStyle(.poloPrimary).disabled(true)
            Button("Next scan") {}.buttonStyle(PoloButtonStyle(.primary, size: .large))
        }
        .padding(PoloSpacing.xl)
        .frame(maxHeight: .infinity)
        .background(PoloColor.surface)
    }
}
