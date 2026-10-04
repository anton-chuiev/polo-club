import PoloDesign
import SwiftUI

/// "Today", "Tomorrow" or the date, in club time.
struct DayHeader: View {
    let viewModel: ScheduleViewModel
    let day: Date

    var body: some View {
        Text(title)
            .font(PoloFont.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        switch viewModel.title(for: day) {
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        case .date(let date):
            var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
            style.timeZone = viewModel.calendar.timeZone
            return date.formatted(style)
        }
    }
}
