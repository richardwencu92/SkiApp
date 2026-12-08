import FirebaseFirestore
import SwiftUI

enum TripHomeReminder: Int, CaseIterable, Identifiable {
    case car = 1
    case room = 2
    case gear = 4

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .car: "Join a car"
        case .room: "Pick a room"
        case .gear: "Review gear checklist"
        }
    }

    var section: TripSection {
        switch self {
        case .car: .rentalCar
        case .room: .lodging
        case .gear: .gear
        }
    }

    static let reservationMask = car.rawValue | room.rawValue

    static func storageKey(tripID: String, userID: String) -> String {
        "tripHomeReminders.\(userID).\(tripID)"
    }

    static func activate(tripID: String, userID: String) {
        let key = storageKey(tripID: tripID, userID: userID)
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) == nil else { return }
        defaults.set(reservationMask | gear.rawValue, forKey: key)
    }

    static func clear(_ mask: Int, key: String) {
        let defaults = UserDefaults.standard
        let current = defaults.integer(forKey: key)
        let remaining = current & ~mask
        guard remaining != current else { return }
        defaults.set(remaining, forKey: key)
    }
}

struct TripDestination: Hashable {
    let id: SkiTrip.ID
    var section: TripSection = .event
    var showsTripTabsTip = false
}

struct TripHomeReminders: View {
    let trip: SharedTrip
    let store: SharedTripStore
    private let key: String
    @AppStorage private var pending: Int
    @State private var listener: ListenerRegistration?

    init(trip: SharedTrip, store: SharedTripStore) {
        self.trip = trip
        self.store = store
        let key = TripHomeReminder.storageKey(tripID: trip.id, userID: store.userID)
        self.key = key
        _pending = AppStorage(wrappedValue: 0, key)
    }

    private var watchesReservations: Bool { pending & TripHomeReminder.reservationMask != 0 }

    var body: some View {
        Group {
            if pending != 0 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your Plan")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(TripHomeReminder.allCases.filter { pending & $0.rawValue != 0 }) { reminder in
                        HStack(spacing: 8) {
                            NavigationLink(value: TripDestination(id: trip.previewID, section: reminder.section)) {
                                Label(reminder.title, systemImage: reminder.section.icon)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)

                            Button {
                                TripHomeReminder.clear(reminder.rawValue, key: key)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Dismiss reminder")
                            .accessibilityHint(reminder.title)
                        }
                    }
                }
                .font(.subheadline)
                .padding(.top, 4)
            }
        }
        .onAppear(perform: updateListener)
        .onChange(of: watchesReservations, updateListener)
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func updateListener() {
        listener?.remove()
        listener = nil
        guard watchesReservations else { return }
        let uid = store.userID
        listener = store.watchPlanning(tripID: trip.id) { result in
            Task { @MainActor in
                guard case .success(let planning) = result else { return }
                var completed = 0
                if planning.carClaims[uid] != nil || planning.cars[uid]?.isEmpty == false {
                    completed |= TripHomeReminder.car.rawValue
                }
                if planning.roomClaims[uid] != nil {
                    completed |= TripHomeReminder.room.rawValue
                }
                TripHomeReminder.clear(completed, key: key)
            }
        }
    }
}
