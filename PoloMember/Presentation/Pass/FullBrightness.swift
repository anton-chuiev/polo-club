import SwiftUI
import UIKit

extension View {
    /// Raises the screen to full brightness while this view is on screen, so a gate scanner reads the QR
    /// in sunlight; the member's own brightness comes back when it leaves or the app goes to the background.
    func fullBrightness() -> some View {
        modifier(FullBrightness())
    }
}

private struct FullBrightness: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var savedBrightness: CGFloat?
    /// A TabView keeps hidden tabs alive and they still see scene changes; only a visible QR may raise brightness.
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isVisible = true
                raise()
            }
            .onDisappear {
                isVisible = false
                restore()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active where isVisible: raise()
                case .background: restore()
                default: break
                }
            }
    }

    private func raise() {
        guard savedBrightness == nil, let screen else { return }
        savedBrightness = screen.brightness
        screen.brightness = 1
    }

    private func restore() {
        guard let savedBrightness, let screen else { return }
        screen.brightness = savedBrightness
        self.savedBrightness = nil
    }

    /// `UIScreen.main` is deprecated; the screen comes from the active window scene.
    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .screen
    }
}
