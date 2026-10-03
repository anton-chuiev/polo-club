import SwiftUI
import UIKit

/// Club palette. Every token resolves per color scheme, so views never branch on `colorScheme`.
public enum PoloColor {
    /// Deep polo green. Lifted in dark mode so it also reads as text on the near-black surface.
    public static let primary = dynamic(light: 0x0F3D2E, dark: 0x449874)
    /// Text and icons drawn on `primary`. Dark in dark mode: cream on the lifted green fails contrast.
    public static let onPrimary = dynamic(light: 0xF5F0E6, dark: 0x0A1A14)
    /// Brass. Fills and highlights only — on cream it is too low-contrast for body text.
    public static let accent = dynamic(light: 0xC9A45C, dark: 0xC9A45C)
    /// Text and icons drawn on `accent`.
    public static let onAccent = dynamic(light: 0x0F3D2E, dark: 0x0A1A14)
    /// Screen background: warm cream / near-black green.
    public static let surface = dynamic(light: 0xF5F0E6, dark: 0x0A1A14)

    public static let allow = dynamic(light: 0x2E9E5B, dark: 0x2E9E5B)
    public static let deny = dynamic(light: 0xC2413A, dark: 0xC2413A)
    public static let pending = dynamic(light: 0xD99A2B, dark: 0xD99A2B)
    /// Text and icons on `allow` and `pending` — white on either is below 4.5:1.
    public static let onStatus = dynamic(light: 0x1A1A1A, dark: 0x1A1A1A)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
