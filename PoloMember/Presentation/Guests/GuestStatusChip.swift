import PoloDesign
import PoloDomain
import SwiftUI

/// Upcoming, valid today, or past — the same chip on the guest list and the guest's pass.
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
