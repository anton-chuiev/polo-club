import EventKit
import EventKitUI
import PoloDomain
import SwiftUI

/// The system "New Event" sheet, prefilled with a club event. On iOS 17+ it runs out of process, so adding an event
/// needs no calendar permission; the app only learns whether the member saved or cancelled.
struct AddToCalendarSheet: UIViewControllerRepresentable {
    let event: ClubEvent
    let store: EKEventStore
    let onFinish: (_ saved: Bool) -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = .draft(for: event, in: store)
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {
        context.coordinator.onFinish = onFinish
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        var onFinish: (Bool) -> Void

        init(onFinish: @escaping (Bool) -> Void) {
            self.onFinish = onFinish
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            onFinish(action == .saved)
        }
    }
}
