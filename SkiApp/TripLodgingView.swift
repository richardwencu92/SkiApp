import Combine
import MapKit
import SwiftUI

struct TripLodgingView: View {
    let trip: SkiTrip
    let onSave: (TripLodging) -> Bool

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access
    @State private var editor: Editor?

    private enum Editor: Hashable, Identifiable {
        case lodging
        case room(LodgingRoomEditor)

        var id: Self { self }
    }

    var body: some View {
        Group {
            if let lodging = trip.lodging {
                List {
                    Section("Lodging Details") {
                        let carCount = (trip.rentals ?? []).filter { !$0.isSample }.count
                        Label(lodging.name, systemImage: "bed.double")
                        if !lodging.address.isEmpty {
                            Label(lodging.address, systemImage: "mappin.and.ellipse")
                                .textSelection(.enabled)
                        }

                        if let capacity = lodging.parkingSpots {
                            let spotsLeft = max(0, capacity - carCount)
                            LabeledContent {
                                Text("\(spotsLeft) of \(capacity) available")
                            } label: {
                                Label("Parking Spots", systemImage: "parkingsign.circle")
                            }
                        }
                        Label(SkiTrip.dateLabel(from: lodging.checkIn, to: lodging.checkout, locale: locale),
                              systemImage: "calendar")
                        if let capacity = lodging.parkingSpots, carCount > capacity {
                            Text("Extra parking needed for \(carCount - capacity) vehicles.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    TripCostSummary(
                        costs: trip.finalizedCosts.map { [$0.lodgingCents] } ?? [lodging.costCents],
                        capacity: trip.capacity,
                        finalizedCount: trip.finalizedCosts?.participantCount
                    )

                    LodgingRoomsSection(trip: trip, rooms: lodging.rooms ?? [], onEdit: { editor = .room($0) }) { rooms in
                        var updated = lodging
                        updated.rooms = rooms
                        return onSave(updated)
                    }

                    if !lodging.notes.isEmpty {
                        Section("Notes") {
                            Text(lodging.notes)
                        }
                    }
                }
                .peakTripList()
            } else {
                ContentUnavailableView {
                    Label("No lodging added", systemImage: "bed.double")
                } actions: {
                    if access?.isOrganizer != false {
                        Button("Add Lodging") { editor = .lodging }
                            .buttonStyle(PeakPanelButtonStyle())
                    }
                }
                .peakPageBackground()
            }
        }
        .toolbar {
            if trip.lodging != nil && access?.isOrganizer != false {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editor = .lodging }
                }
            }
        }
        .sheet(item: $editor) { editor in
            Group {
                switch editor {
                case .lodging:
                    TripLodgingForm(
                        lodging: trip.lodging ?? TripLodging(checkIn: trip.startDate, checkout: trip.endDate),
                        locale: locale,
                        isNew: trip.lodging == nil,
                        onSave: onSave
                    )
                case .room(let roomEditor):
                    roomForm(for: roomEditor)
                }
            }
            .presentationDetents([.large])
        }
    }

    @ViewBuilder
    private func roomForm(for editor: LodgingRoomEditor) -> some View {
        switch editor {
        case .add:
            LodgingRoomForm { name, counts in
                guard let counts else { return false }
                return saveRoom(id: nil, name: name, counts: counts)
            }
        case .edit(let id):
            if let room = trip.lodging?.rooms?.first(where: { $0.id == id }) {
                LodgingRoomForm(room: room) { name, counts in
                    saveRoom(id: id, name: name, counts: counts)
                }
            } else {
                ContentUnavailableView("Room No Longer Available", systemImage: "bed.double")
            }
        }
    }

    private func saveRoom(id: UUID?, name: String, counts: TripRoom.BedCounts?) -> Bool {
        guard access?.isOrganizer != false, var lodging = trip.lodging else { return false }
        var rooms = lodging.rooms ?? []
        if let id {
            guard let index = rooms.firstIndex(where: { $0.id == id }) else { return false }
            if let counts {
                guard counts.sleepingSpots >= rooms[index].occupants.count else { return false }
                rooms[index].updateBedCounts(counts)
            }
            rooms[index].name = name
        } else if let counts {
            rooms.append(TripRoom(name: name, bedCounts: counts))
        } else {
            return false
        }
        lodging.rooms = rooms
        return onSave(lodging)
    }
}

private struct TripLodgingForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripLodging
    @State private var cost: String
    let locale: Locale
    @State private var showSaveError = false

    let isNew: Bool
    let onSave: (TripLodging) -> Bool

    init(lodging: TripLodging, locale: Locale, isNew: Bool, onSave: @escaping (TripLodging) -> Bool) {
        _draft = State(initialValue: lodging)
        _cost = State(initialValue: TripCost.input(lodging.costCents, locale: locale))
        self.locale = locale
        self.isNew = isNew
        self.onSave = onSave
    }

    private var parkingCount: Binding<Int> {
        Binding(
            get: { draft.parkingSpots ?? -1 },
            set: { draft.parkingSpots = $0 < 0 ? nil : $0 }
        )
    }

    private var trimmedDraft: TripLodging {
        var lodging = draft
        lodging.name = lodging.name.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.address = lodging.address.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.notes = lodging.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.costCents = TripCost.cents(from: cost, locale: locale)
        return lodging
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Lodging Details") {
                    TextField("Property name", text: $draft.name)
                        .peakInputBox()
                    LodgingAddressField(address: $draft.address)
                    TripCountStepper(value: parkingCount, minimum: -1, maximum: TripCountLimit.parkingSpots) {
                        LabeledContent("Parking Spots") {
                            if let spots = draft.parkingSpots {
                                Text(spots, format: .number)
                            } else {
                                Text("Not set")
                            }
                        }
                    }
                    TripDateRangeField(
                        start: $draft.checkIn,
                        end: $draft.checkout,
                        title: "Check-in and Check-out",
                        calendarTitle: "Stay Dates"
                    )
                }

                TripCostField(cost: $cost, locale: locale, isRequired: isNew)

                Section("Notes") {
                    TextField("Parking, check-in instructions, or other details", text: $draft.notes, axis: .vertical)
                        .peakInputBox()
                        .keyboardDoneToolbar()
                }
            }
            .peakTripList()
            .navigationTitle(Text(isNew ? "Add Lodging" : "Edit Lodging"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if onSave(trimmedDraft) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(trimmedDraft.name.isEmpty || draft.checkout < draft.checkIn || !TripCost.isValid(cost, locale: locale, required: isNew))
                }
            }
            .alert("Couldn’t Save Lodging", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

private struct LodgingAddressField: View {
    @Binding var address: String
    @FocusState private var focused: Bool
    @StateObject private var suggestions = LodgingAddressSuggestions()

    private var query: String {
        focused ? address.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    var body: some View {
        TextField("Address", text: $address, axis: .vertical)
            .peakInputBox()
            .textContentType(.fullStreetAddress)
            .focused($focused)
            .keyboardDoneToolbar(focus: $focused)
            .onChange(of: query) { _, value in suggestions.search(value) }
            .onDisappear { suggestions.search("") }

        if focused {
            ForEach(suggestions.matches.prefix(5), id: \.self) { match in
                Button {
                    address = [match.title, match.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
                    focused = false
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(match.title)
                        if !match.subtitle.isEmpty {
                            Text(match.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

private final class LodgingAddressSuggestions: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var matches: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.resultTypes = .address
        completer.delegate = self
    }

    func search(_ query: String) {
        matches = []
        guard query.count >= 3 else {
            completer.cancel()
            completer.queryFragment = ""
            return
        }
        completer.queryFragment = query
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard completer.queryFragment.count >= 3 else { return }
        matches = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        matches = []
    }
}
