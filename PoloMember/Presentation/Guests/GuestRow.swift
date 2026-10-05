import PoloData
import PoloDesign
import PoloDomain
import SwiftUI

/// One sponsored guest: name, visit day and whether the pass is upcoming, valid today or past.
struct GuestRow: View {
    let guest: GuestPass
    let status: Sponsorship.Status

    var body: some View {
        GlassCard {
            HStack(spacing: PoloSpacing.m) {
                VStack(alignment: .leading, spacing: PoloSpacing.xxs) {
                    Text(guest.sponsorship.guestName)
                        .font(PoloFont.headline)
                        .foregroundStyle(.primary)
                    Text(guest.sponsorship.visitDate.formatted(.clubDay))
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: PoloSpacing.s)
                GuestStatusChip(status: status)
                Image(systemName: "chevron.right")
                    .font(PoloFont.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
