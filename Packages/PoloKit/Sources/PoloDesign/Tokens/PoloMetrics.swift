import SwiftUI

/// Spacing scale (points).
public enum PoloSpacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

/// Corner radii, always drawn with `.continuous` curvature.
public enum PoloRadius {
    public static let chip: CGFloat = 8
    public static let button: CGFloat = 16
    public static let card: CGFloat = 24
}

/// Minimum heights for tappable controls.
public enum PoloTapTarget {
    /// Apple's 44 pt minimum plus breathing room.
    public static let regular: CGFloat = 50
    /// Guard app: one-handed, outdoors, possibly gloved.
    public static let large: CGFloat = 64
}

/// Semantic text styles. All are Dynamic Type text styles — never fixed sizes.
public enum PoloFont {
    /// ALLOWED / DENIED headers, big numbers.
    public static let display = Font.largeTitle.bold()
    public static let title = Font.title2.weight(.semibold)
    public static let headline = Font.headline
    public static let body = Font.body
    public static let caption = Font.caption
    /// Licence plates and ids: fixed-width so characters line up and read unambiguously.
    public static let plate = Font.title3.monospaced().bold()
}
