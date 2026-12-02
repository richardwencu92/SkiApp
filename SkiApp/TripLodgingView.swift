import SwiftUI

struct TripLodgingView: View {
    let trip: SkiTrip
    let onSave: (TripLodging) -> Bool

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
                    }

                    Section("Stay") {
                        LabeledContent("Check-in") {
                            Text(lodging.checkIn, format: .dateTime.month().day().year())
                        }
                        LabeledContent("Checkout") {
                            Text(lodging.checkout, format: .dateTime.month().day().year())
                        }
                    }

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
                    Button("Add Lodging") { isEditing = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .toolbar {
            if trip.lodging != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            TripLodgingForm(
                lodging: trip.lodging ?? TripLodging(checkIn: trip.startDate, checkout: trip.endDate),
                isNew: trip.lodging == nil,
                onSave: onSave
            )
        }
    }
}

private struct TripLodgingForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripLodging
    @State private var showSaveError = false

    let isNew: Bool
    let onSave: (TripLodging) -> Bool

    init(lodging: TripLodging, isNew: Bool, onSave: @escaping (TripLodging) -> Bool) {
        _draft = State(initialValue: lodging)
        self.isNew = isNew
        self.onSave = onSave
    }

    private var trimmedDraft: TripLodging {
        var lodging = draft
        lodging.name = lodging.name.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.address = lodging.address.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.notes = lodging.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return lodging
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Property") {
                    TextField("Property name", text: $draft.name)
                    TextField("Address", text: $draft.address, axis: .vertical)
                }

                Section("Stay") {
                    DatePicker("Check-in", selection: $draft.checkIn, displayedComponents: .date)
                    DatePicker("Checkout", selection: $draft.checkout, in: draft.checkIn..., displayedComponents: .date)
                }

                Section("Notes") {
                    TextField("Parking, check-in instructions, or other details", text: $draft.notes, axis: .vertical)
                }
            }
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
                    .disabled(trimmedDraft.name.isEmpty || draft.checkout < draft.checkIn)
                }
            }
            .alert("Couldn’t Save Lodging", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
