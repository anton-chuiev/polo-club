import PoloDesign
import PoloDomain
import SwiftUI

/// Full-screen verdict, readable at arm's length: the whole top half is the status color.
struct ScanResultView: View {
    let content: ScanResultContent
    let onNext: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            verdict
            details
        }
        .background(PoloColor.surface)
    }

    private var verdict: some View {
        VStack(spacing: PoloSpacing.m) {
            Image(systemName: isAllowed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.system(size: 96, weight: .bold))
                .accessibilityHidden(true)
            Text(content.title.uppercased())
                .font(PoloFont.display)
        }
        .foregroundStyle(isAllowed ? PoloColor.onStatus : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isAllowed ? PoloColor.allow : PoloColor.deny)
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: PoloSpacing.m) {
            HStack(spacing: PoloSpacing.s) {
                StatusChip(content.status)
                if content.isGuest {
                    guestBadge
                }
            }
            Text(content.headline)
                .font(PoloFont.title)
            if let detail = content.detail {
                Text(detail)
                    .font(PoloFont.body)
                    .foregroundStyle(.secondary)
            }
            if content.showsLogWarning {
                Label("Not saved to the scan log", systemImage: "exclamationmark.triangle.fill")
                    .font(PoloFont.caption)
                    .foregroundStyle(PoloColor.pending)
            }
            Spacer(minLength: PoloSpacing.l)
            Button("Next scan", action: onNext)
                .buttonStyle(PoloButtonStyle(.primary, size: .large))
        }
        .padding(PoloSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Brass, as on the member's guest list — the guard tells a guest from a member at a glance.
    private var guestBadge: some View {
        Label("GUEST", systemImage: "person.badge.plus")
            .font(PoloFont.caption.weight(.bold))
            .foregroundStyle(PoloColor.onAccent)
            .padding(.horizontal, PoloSpacing.m)
            .padding(.vertical, PoloSpacing.xs + PoloSpacing.xxs)
            .background(PoloColor.accent, in: Capsule())
    }

    private var isAllowed: Bool {
        content.status == .allowed
    }
}

#Preview("Allowed") {
    let pass = Pass(id: UUID(), memberId: UUID(), kind: .member, validFrom: .now, validUntil: .now.addingTimeInterval(86_400 * 90))
    if let content = ScanResultContent(.decided(GateVerdict(decision: .allow(pass)), isLogged: true)) {
        ScanResultView(content: content) {}
    }
}

#Preview("Guest") {
    let today = Calendar.club.startOfDay(for: .now)
    let pass = Pass(id: UUID(), memberId: UUID(), kind: .guest(sponsorId: UUID()), validFrom: today, validUntil: today.addingTimeInterval(86_400))
    if let content = ScanResultContent(.decided(GateVerdict(decision: .allow(pass)), isLogged: true)) {
        ScanResultView(content: content) {}
    }
}

#Preview("Denied") {
    if let content = ScanResultContent(.decided(GateVerdict(decision: .deny(.staleCode, pass: nil)), isLogged: false)) {
        ScanResultView(content: content) {}
            .preferredColorScheme(.dark)
    }
}
