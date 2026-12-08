import EventKitUI
import SwiftUI

struct AddTripToCalendarButton: View {
    let trip: SkiTrip
    @State private var showingEditor = false

    var body: some View {
        Button("Add to Calendar", systemImage: "calendar.badge.plus") {
            showingEditor = true
        }
        .sheet(isPresented: $showingEditor) {
            TripCalendarEventEditor(trip: trip)
                .ignoresSafeArea()
        }
    }
}

private struct TripCalendarEventEditor: UIViewControllerRepresentable {
    let trip: SkiTrip
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let editor = EKEventEditViewController()
        let store = EKEventStore()
        let calendar = Calendar.current
        let event = EKEvent(eventStore: store)
        event.title = trip.name
        event.location = trip.resort
        event.isAllDay = true
        event.startDate = calendar.startOfDay(for: trip.startDate)
        // The trip includes its last day. Calendar's all-day end date is exclusive.
        let lastDay = calendar.startOfDay(for: trip.endDate)
        event.endDate = calendar.date(byAdding: .day, value: 1, to: lastDay)

        editor.eventStore = store
        editor.event = event
        editor.editViewDelegate = context.coordinator
        return editor
    }

    func updateUIViewController(_ editor: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}
