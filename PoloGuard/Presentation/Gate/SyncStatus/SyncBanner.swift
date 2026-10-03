import PoloData
import PoloDesign
import SwiftUI

/// Top-of-gate strip showing the last sync outcome.
struct SyncBanner: View {
    let content: SyncBannerContent

    var body: some View {
        GlassCard(padding: PoloSpacing.m) {
            HStack(spacing: PoloSpacing.m) {
                StatusChip(content.chip, title: content.chipTitle)
                Text(content.message)
                    .font(PoloFont.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Offline") {
    SyncBanner(content: SyncBannerContent(.init(outcome: .offline, pendingCount: 3, reportedAt: .now)))
        .padding()
}

#Preview("Synced") {
    SyncBanner(content: SyncBannerContent(.init(outcome: .completed, pendingCount: 0, reportedAt: .now)))
        .padding()
        .preferredColorScheme(.dark)
}
