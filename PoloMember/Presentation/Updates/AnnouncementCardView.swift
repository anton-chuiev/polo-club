import PoloDesign
import PoloDomain
import SwiftUI

/// One feed item: category, age, unread dot, title and a two-line preview. Urgent notices get an amber edge.
struct AnnouncementCardView: View {
    let announcement: Announcement
    let isUnread: Bool
    let now: Date

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: PoloSpacing.xs) {
                HStack(spacing: PoloSpacing.s) {
                    CategoryTag(category: announcement.category)
                    if announcement.isPinned {
                        Image(systemName: "pin.fill")
                            .font(PoloFont.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Pinned")
                    }
                    Spacer()
                    Text(age)
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                    if isUnread {
                        Circle()
                            .fill(PoloColor.accent)
                            .frame(width: 10, height: 10)
                            .accessibilityLabel("Unread")
                    }
                }
                Text(announcement.title)
                    .font(PoloFont.headline)
                    .foregroundStyle(.primary)
                Text(announcement.body)
                    .font(PoloFont.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay {
            if announcement.category == .urgent {
                RoundedRectangle(cornerRadius: PoloRadius.card, style: .continuous)
                    .stroke(PoloColor.pending, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// One formatter for every card: creating it per render is wasteful.
    private static let ageFormatter = RelativeDateTimeFormatter()

    private var age: String {
        Self.ageFormatter.localizedString(for: announcement.publishedAt, relativeTo: now)
    }
}
