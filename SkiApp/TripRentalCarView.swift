import SwiftUI

struct TripRentalCarView: View {
    let trip: SkiTrip
    let onSave: ([TripRental]) -> Bool

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access
    @State private var editor: TripRental?
    @State private var showAssignmentError = false

    private var rentals: [TripRental] {
        if let saved = trip.rentals {
            return saved
        }

        // Reuse IDs so an edit opened on a sample replaces the same row on save.
        var examples = [TripRental(id: trip.id, driver: "You", vehicleType: "SUV", seats: 4, hasAWD: true, hasSkiRack: true, isSample: true)]
        if let participant = trip.participants?.first {
            examples.append(TripRental(id: participant.id, driver: participant.name, vehicleType: "Minivan", seats: 6, hasSkiRack: true, isSample: true))
        }
        return examples
    }

    private var assignedPeople: Set<UUID> {
        Set(rentals.flatMap { $0.passengerIDs ?? [] }).union(access?.rentalDriverIDs ?? [])
    }

    var body: some View {
        List {
            Section {
                ForEach(rentals) { rental in
                    VStack(alignment: .leading, spacing: 6) {
                        if canEdit(rental) {
                            Button {
                                editor = rental
                            } label: {
                                rentalRow(rental)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityHint("Edit rental")
                        } else {
                            rentalRow(rental)
                        }

                        let isOwnCar = access?.ownedRentalIDs.contains(rental.id) == true
                        if isOwnCar {
                            Label("You’re driving", systemImage: "steeringwheel")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        TripSeatControls(
                            trip: trip,
                            members: rental.passengerIDs ?? [],
                            assigned: assignedPeople,
                            capacity: rental.seats,
                            joinTitle: isOwnCar ? "Add Passenger" : "Join Car",
                            leaveTitle: "Leave Car",
                            reservedSpots: 1
                        ) { passengers in
                            var updated = rentals
                            guard let index = updated.firstIndex(where: { $0.id == rental.id }) else { return }
                            updated[index].passengerIDs = passengers
                            showAssignmentError = !onSave(updated)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if access?.ownedRentalIDs.isEmpty != false {
                    Button("Add Rental Car", systemImage: "plus") {
                        editor = TripRental(driver: access?.displayName ?? "", vehicleType: "", seats: 4)
                    }
                }
            } header: {
                Text("Drivers")
            } footer: {
                Text("Seat counts include the driver.")
            }
            TripCostSummary(
                costs: trip.finalizedCosts.map { [$0.carCents] } ?? rentals.map(\.costCents),
                capacity: trip.capacity,
                finalizedCount: trip.finalizedCosts?.participantCount
            )
        }
        .peakPageBackground()
        .alert("Couldn’t Save Rental Cars", isPresented: $showAssignmentError) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $editor) { rental in
            TripRentalForm(
                rental: rental,
                locale: locale,
                isNew: !rentals.contains { $0.id == rental.id },
                lockedDriver: access?.lockedRentalDrivers[rental.id] ?? access?.displayName
            ) { updated in
                var revised = rentals
                if let index = revised.firstIndex(where: { $0.id == rental.id }) {
                    if let updated {
                        revised[index] = updated
                    } else {
                        revised.remove(at: index)
                    }
                } else if let updated {
                    guard access?.ownedRentalIDs.isEmpty != false else { return false }
                    revised.append(updated)
                }
                return onSave(revised)
            }
        }
    }

    private func canEdit(_ rental: TripRental) -> Bool {
        guard let access else { return true }
        return access.isOrganizer || access.ownedRentalIDs.contains(rental.id)
    }

    private func rentalRow(_ rental: TripRental) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(rental.driver)
                    .font(.headline)
                Spacer()
                Text("\(rental.seats + 1) seats")
                    .foregroundStyle(.secondary)
                if canEdit(rental) {
                    Image(systemName: "pencil")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }

            Label(rental.vehicleType, systemImage: "car.side.fill")
                .font(.subheadline)
            if access?.isOrganizer != false, let cost = rental.costCents {
                Text(TripCost.amount(cost).formatted(.currency(code: "USD").locale(locale)))
                    .font(.subheadline)
            }

            HStack(spacing: 14) {
                if rental.hasAWD {
                    Label("AWD", systemImage: "axle.2")
                }
                if rental.hasSkiRack {
                    Label("Ski rack", systemImage: "figure.skiing.downhill")
                }
                if rental.isSample {
                    Text("Sample")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct TripRentalForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripRental
    @State private var cost: String
    let locale: Locale
    @State private var showSaveError = false

    let isNew: Bool
    let lockedDriver: String?
    let onSave: (TripRental?) -> Bool

    init(rental: TripRental, locale: Locale, isNew: Bool, lockedDriver: String?, onSave: @escaping (TripRental?) -> Bool) {
        _draft = State(initialValue: rental)
        _cost = State(initialValue: TripCost.input(rental.costCents, locale: locale))
        self.locale = locale
        self.isNew = isNew
        self.lockedDriver = lockedDriver
        self.onSave = onSave
    }

    private var normalizedDraft: TripRental {
        var rental = draft
        rental.driver = lockedDriver ?? rental.driver.trimmingCharacters(in: .whitespacesAndNewlines)
        rental.vehicleType = rental.vehicleType.trimmingCharacters(in: .whitespacesAndNewlines)
        rental.isSample = false
        rental.costCents = TripCost.cents(from: cost, locale: locale)
        return rental
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vehicle") {
                    if let lockedDriver {
                        LabeledContent("Driver", value: lockedDriver)
                    } else {
                        TextField("Driver", text: $draft.driver)
                    }
                    TextField("Vehicle type", text: $draft.vehicleType)
                    Stepper("Total seats: \(draft.seats + 1)", value: $draft.seats, in: (draft.passengerIDs?.count ?? 0)...15)
                }
                TripCostField(cost: $cost, locale: locale, isRequired: isNew)
                Section("Equipment") {
                    Toggle("AWD", isOn: $draft.hasAWD)
                    Toggle("Ski rack", isOn: $draft.hasSkiRack)
                }
                if !isNew {
                    Button("Remove Rental Car", role: .destructive) { finish(with: nil) }
                }
            }
            .peakPageBackground()
            .navigationTitle(Text(isNew ? "Add Rental Car" : "Edit Rental Car"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { finish(with: normalizedDraft) }
                        .disabled(normalizedDraft.driver.isEmpty || normalizedDraft.vehicleType.isEmpty || !TripCost.isValid(cost, locale: locale, required: isNew))
                }
            }
            .alert("Couldn’t Save Rental Cars", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func finish(with rental: TripRental?) {
        if onSave(rental) {
            dismiss()
        } else {
            showSaveError = true
        }
    }
}
