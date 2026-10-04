import PoloDesign
import SwiftUI

/// Upcoming events in sections per club day.
struct ScheduleListView: View {
    let viewModel: ScheduleViewModel

    var body: some View {
        if viewModel.sections.isEmpty {
            ContentUnavailableView(
                "No upcoming events", systemImage: "calendar",
                description: Text("New matches and club events will appear here.")
            )
        } else {
            LazyVStack(alignment: .leading, spacing: PoloSpacing.m) {
                ForEach(viewModel.sections) { section in
                    DayHeader(viewModel: viewModel, day: section.day)
                        .padding(.top, PoloSpacing.s)
                    EventCards(viewModel: viewModel, events: section.events)
                }
            }
        }
    }
}
