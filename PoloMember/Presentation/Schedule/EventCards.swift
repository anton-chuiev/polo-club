import PoloDomain
import SwiftUI

/// The cards for a run of events, wired to the view model's "Add to Calendar".
struct EventCards: View {
    let viewModel: ScheduleViewModel
    let events: [ClubEvent]

    var body: some View {
        ForEach(events) { event in
            EventCardView(
                event: event,
                timeZone: viewModel.calendar.timeZone,
                isAdded: viewModel.isAdded(event),
                onAdd: { viewModel.addToCalendar(event) }
            )
        }
    }
}
