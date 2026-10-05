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

struct GuestStatusChip: View {
    let status: Sponsorship.Status

    var body: some View {
        switch status {
        case .upcoming: StatusChip(.pending, title: "Upcoming")
        case .today: StatusChip(.allowed, title: "Today")
        // No status colour: nothing to act on, and the offline chip's icon would mislead.
        case .past:
            Text("Past")
                .font(PoloFont.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// A visit day as the club counts it — "Mon, 12 Oct 2026" — wherever the phone is.
    static var clubDay: Date.FormatStyle {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).weekday(.abbreviated)
        style.timeZone = Calendar.club.timeZone
        return style
    }
}
