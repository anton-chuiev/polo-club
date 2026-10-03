import SwiftUI

/// Capsule showing a gate or sync status. Always icon + text, never color alone.
public struct StatusChip: View {
    public enum Status: Sendable {
        case allowed
        case denied
        case pending
        case offline
    }

    private let status: Status
    private let title: String?

    /// `title` overrides the default label, e.g. "Offline · 7 pending".
    public init(_ status: Status, title: String? = nil) {
        self.status = status
        self.title = title
    }

    public var body: some View {
        Label(title ?? defaultTitle, systemImage: symbol)
            .font(PoloFont.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, PoloSpacing.m)
            .padding(.vertical, PoloSpacing.xs + PoloSpacing.xxs)
            .background(background, in: Capsule())
    }

    private var defaultTitle: String {
        switch status {
        case .allowed: "Allowed"
        case .denied: "Denied"
        case .pending: "Pending"
        case .offline: "Offline"
        }
    }

    private var symbol: String {
        switch status {
        case .allowed: "checkmark.circle.fill"
        case .denied: "xmark.octagon.fill"
        case .pending: "clock.fill"
        case .offline: "wifi.slash"
        }
    }

    private var background: Color {
        switch status {
        case .allowed: PoloColor.allow
        case .denied: PoloColor.deny
        case .pending, .offline: PoloColor.pending
        }
    }

    /// White only on red: on green and amber it falls below 4.5:1.
    private var foreground: Color {
        switch status {
        case .denied: .white
        case .allowed, .pending, .offline: PoloColor.onStatus
        }
    }
}

#Preview("Light") {
    StatusChipsPreview()
}

#Preview("Dark") {
    StatusChipsPreview()
        .preferredColorScheme(.dark)
}

private struct StatusChipsPreview: View {
    var body: some View {
        VStack(spacing: PoloSpacing.m) {
            StatusChip(.allowed)
            StatusChip(.denied)
            StatusChip(.pending)
            StatusChip(.offline, title: "Offline · 7 pending")
        }
        .padding(PoloSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PoloColor.surface)
    }
}
