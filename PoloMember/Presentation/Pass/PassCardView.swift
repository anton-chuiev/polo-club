import PoloData
import PoloDesign
import PoloDomain
import SwiftUI

/// Who the pass belongs to and whether it's valid today.
struct PassCardView: View {
    let memberPass: MemberPass
    let status: PassViewModel.Status

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: PoloSpacing.m) {
                HStack(spacing: PoloSpacing.m) {
                    Monogram(size: 48)
                    VStack(alignment: .leading, spacing: PoloSpacing.xxs) {
                        Text(memberPass.member.fullName)
                            .font(PoloFont.title)
                        Text(tierTitle)
                            .font(PoloFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                HStack {
                    Text(validityText)
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: PoloSpacing.s)
                    statusChip
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var tierTitle: String {
        switch memberPass.member.tier {
        case .full: "Full Member"
        case .junior: "Junior Member"
        case .social: "Social Member"
        }
    }

    private var validityText: String {
        let pass = memberPass.pass
        return switch status {
        case .notYetValid: "Valid from \(pass.validFrom.formatted(date: .abbreviated, time: .omitted))"
        case .active, .expired: "Valid until \(pass.validUntil.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    private var statusChip: StatusChip {
        switch status {
        case .active: StatusChip(.allowed, title: "Active")
        case .notYetValid: StatusChip(.pending, title: "Not yet valid")
        case .expired: StatusChip(.denied, title: "Expired")
        }
    }
}
