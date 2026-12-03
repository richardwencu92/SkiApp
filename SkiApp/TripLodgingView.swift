import SwiftUI

struct TripLodgingView: View {
    let trip: SkiTrip
    let onSave: (TripLodging) -> Bool

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access
    @State private var isEditing = false

    var body: some View {
        Group {
            if let lodging = trip.lodging {
                List {
                    Section("Property") {
                        Label(lodging.name, systemImage: "bed.double")
                        if !lodging.address.isEmpty {
                            Label(lodging.address, systemImage: "mappin.and.ellipse")
                                .textSelection(.enabled)
                        }

                        if let capacity = lodging.parkingSpots {
                            let carCount = (trip.rentals ?? []).filter { !$0.isSample }.count
                            let spotsLeft = max(0, capacity - carCount)
                            LabeledContent {
                                Text("\(spotsLeft) of \(capacity) left")
                            } label: {
                                Label("Parking Spots", systemImage: "parkingsign.circle")
                            }
                            if carCount > capacity {
                                Text("Extra parking needed for \(carCount - capacity) vehicles.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section("Stay") {
                        LabeledContent("Check-in") {
                            Text(lodging.checkIn, format: .dateTime.month().day().year())
                        }
                        LabeledContent("Checkout") {
                            Text(lodging.checkout, format: .dateTime.month().day().year())
                        }
                    }

                    TripCostSummary(costs: [lodging.costCents], participantCount: trip.participantCount)

                    LodgingRoomsSection(trip: trip, rooms: lodging.rooms ?? []) { rooms in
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
            } else {
                ContentUnavailableView {
                    Label("No lodging added", systemImage: "bed.double")
                } actions: {
                    if access?.isOrganizer != false {
                        Button("Add Lodging") { isEditing = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .peakPageBackground()
        .toolbar {
            if trip.lodging != nil && access?.isOrganizer != false {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            TripLodgingForm(
                lodging: trip.lodging ?? TripLodging(checkIn: trip.startDate, checkout: trip.endDate),
                locale: locale,
                isNew: trip.lodging == nil,
                onSave: onSave
            )
        }
    }
}

private struct TripLodgingForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripLodging
    @State private var cost: String
    @State private var parkingSpots: String
    let locale: Locale
    @State private var showSaveError = false

    let isNew: Bool
    let onSave: (TripLodging) -> Bool

    init(lodging: TripLodging, locale: Locale, isNew: Bool, onSave: @escaping (TripLodging) -> Bool) {
        _draft = State(initialValue: lodging)
        _parkingSpots = State(initialValue: lodging.parkingSpots.map(String.init) ?? "")
        _cost = State(initialValue: TripCost.input(lodging.costCents, locale: locale))
        self.locale = locale
        self.isNew = isNew
        self.onSave = onSave
    }

    private var parkingInput: String {
        parkingSpots.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isParkingValid: Bool {
        parkingInput.isEmpty || Int(parkingInput).map { $0 >= 0 } == true
    }

    private var trimmedDraft: TripLodging {
        var lodging = draft
        lodging.name = lodging.name.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.address = lodging.address.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.notes = lodging.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.costCents = TripCost.cents(from: cost, locale: locale)
        lodging.parkingSpots = Int(parkingInput)
        return lodging
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Property") {
                    TextField("Property name", text: $draft.name)
                    TextField("Address", text: $draft.address, axis: .vertical)
                    TextField("Parking Spots", text: $parkingSpots)
                        .keyboardType(.numberPad)
                    if !isParkingValid {
                        Text("Enter a whole number of parking spots.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Stay") {
                    DatePicker("Check-in", selection: $draft.checkIn, displayedComponents: .date)
                    DatePicker("Checkout", selection: $draft.checkout, in: draft.checkIn..., displayedComponents: .date)
                }

                TripCostField(cost: $cost, locale: locale)

                Section("Notes") {
                    TextField("Parking, check-in instructions, or other details", text: $draft.notes, axis: .vertical)
                }
            }
            .peakPageBackground()
            .navigationTitle(Text(isNew ? "Add Lodging" : "Edit Lodging"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.checkIn) {
                draft.checkout = max(draft.checkIn, draft.checkout)
            }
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
                    .disabled(trimmedDraft.name.isEmpty || draft.checkout < draft.checkIn || !TripCost.isValid(cost, locale: locale) || !isParkingValid)
                }
            }
            .alert("Couldn’t Save Lodging", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
