import PoloDesign
import SwiftUI
import UIKit

/// The system month calendar (`UICalendarView`) — SwiftUI has none. Dots mark days with events; the selected day
/// is tinted club gold. Days before today can't be picked: the schedule only holds upcoming events.
struct MonthCalendarView: UIViewRepresentable {
    let calendar: Calendar
    let today: Date
    let eventDays: Set<Date>
    let selectedDay: Date
    let onSelect: (Date) -> Void

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = calendar
        view.timeZone = calendar.timeZone
        view.tintColor = UIColor(PoloColor.accent)
        view.availableDateRange = DateInterval(start: today, end: .distantFuture)
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        selection.selectedDate = components(of: selectedDay)
        view.selectionBehavior = selection
        context.coordinator.decoratedDays = eventDays
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let changed = coordinator.decoratedDays.symmetricDifference(eventDays)
        coordinator.decoratedDays = eventDays
        if !changed.isEmpty {
            view.reloadDecorations(forDateComponents: changed.map(components), animated: true)
        }
        if let selection = view.selectionBehavior as? UICalendarSelectionSingleDate,
           selection.selectedDate.flatMap(calendar.date(from:)) != selectedDay {
            selection.setSelected(components(of: selectedDay), animated: true)
        }
    }

    /// `UICalendarView` sizes itself to its width; without this it collapses inside a `ScrollView`.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.intrinsicContentSize.width
        let size = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return CGSize(width: width, height: size.height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    private func components(of day: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: day)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: MonthCalendarView
        /// The days decorated last time, so an update reloads only the ones that changed.
        var decoratedDays: Set<Date> = []

        init(parent: MonthCalendarView) {
            self.parent = parent
        }

        func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            guard let day = parent.calendar.date(from: dateComponents), parent.eventDays.contains(day) else { return nil }
            return .default(color: UIColor(PoloColor.primary), size: .small)
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            // Tapping the selected day again deselects it; keep showing that day's events.
            guard let dateComponents, let day = parent.calendar.date(from: dateComponents) else { return }
            parent.onSelect(day)
        }
    }
}
