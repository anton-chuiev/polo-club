import PoloDesign
import PoloDomain
import SwiftUI

/// The full announcement: a category header, title, date, body and the event it's about.
/// Opening it marks it read.
struct AnnouncementDetailView: View {
    let viewModel: UpdatesViewModel
    let announcement: Announcement
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize = 56

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoloSpacing.l) {
                header
                VStack(alignment: .leading, spacing: PoloSpacing.s) {
                    CategoryTag(category: announcement.category)
                    Text(announcement.title)
                        .font(PoloFont.title)
                    Text(publishedText)
                        .font(PoloFont.caption)
                        .foregroundStyle(.secondary)
                }
                Text(announcement.body)
                    .font(PoloFont.body)
                if let event = viewModel.relatedEvent(for: announcement) {
                    Text("Related event")
                        .font(PoloFont.headline)
                        .accessibilityAddTraits(.isHeader)
                    EventCardView(
                        event: event,
                        timeZone: ClubEvent.clubTimeZone,
                        isAdded: viewModel.isAdded(event),
                        onAdd: { viewModel.addToCalendar(event) }
                    )
                }
            }
            .padding(PoloSpacing.l)
        }
        .background(PoloColor.surface)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.markRead(announcement) }
    }

    /// Stands in for a hero image: the mock club has no images, so the category colour and symbol carry it.
    private var header: some View {
        RoundedRectangle(cornerRadius: PoloRadius.card)
            .fill(announcement.category.color.gradient)
            .frame(height: 140)
            .overlay {
                Image(systemName: announcement.category.systemImage)
                    .font(.system(size: heroIconSize))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .accessibilityHidden(true)
    }

    private var publishedText: String {
        var style = Date.FormatStyle(date: .long, time: .shortened)
        style.timeZone = ClubEvent.clubTimeZone
        return announcement.publishedAt.formatted(style)
    }
}
