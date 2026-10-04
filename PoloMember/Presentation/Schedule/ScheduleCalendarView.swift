import PoloDesign
import SwiftUI

/// A month calendar with dots on event days, and the selected day's events below it.
struct ScheduleCalendarView: View {
    let viewModel: ScheduleViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: PoloSpacing.m) {
            GlassCard {
                MonthCalendarView(
                    calendar: viewModel.calendar,
                    today: viewModel.today,
                    eventDays: viewModel.eventDays,
                    selectedDay: viewModel.selectedDay,
                    onSelect: { viewModel.select($0) }
                )
            }
            DayHeader(viewModel: viewModel, day: viewModel.selectedDay)
            let events = viewModel.events(on: viewModel.selectedDay)
            if events.isEmpty {
                Text("No events on this day.")
                    .font(PoloFont.body)
                    .foregroundStyle(.secondary)
            } else {
                EventCards(viewModel: viewModel, events: events)
            }
        }
    }
}
