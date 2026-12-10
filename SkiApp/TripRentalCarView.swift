import SwiftUI

struct TripRentalCarView<Flights: View>: View {
    let trip: SkiTrip
    let onSave: ([TripRental]) -> Bool
    @ViewBuilder let flights: () -> Flights

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access
    @State private var editor: TripRental?
    @State private var showAssignmentError = false

    private var rentals: [TripRental] {
        (trip.rentals ?? []).filter { !$0.isSample }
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
                            joinTitle: "Join Car",
                            assignTitle: "Add Passenger",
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
            flights()
        }
        .peakTripList()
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
            .presentationDetents([.large])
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
                    .font(PeakTheme.display(.headline))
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
                Text(TripCost.amount(cost).formatted(TripCost.displayFormat(locale: locale)))
                    .font(.subheadline)
            }

            HStack(spacing: 14) {
                if rental.hasAWD {
                    Label("AWD", systemImage: "axle.2")
                }
                if rental.hasSkiRack {
                    Label("Ski rack", systemImage: "figure.skiing.downhill")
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
            List {
                Section("Vehicle") {
                    if let lockedDriver {
                        LabeledContent("Driver", value: lockedDriver)
                    } else {
                        TextField("Driver", text: $draft.driver)
                            .peakInputBox()
                    }
                    TextField("Vehicle type", text: $draft.vehicleType)
                        .peakInputBox()
                    Toggle("AWD", isOn: $draft.hasAWD)
                    TripCountStepper(
                        value: $draft.seats,
                        minimum: draft.passengerIDs?.count ?? 0,
                        maximum: TripCountLimit.passengerSeats
                    ) {
                        Text("Total seats: \(draft.seats + 1)")
                    }
                }
                TripCostField(cost: $cost, locale: locale, isRequired: isNew)
                TripPayerPicker(payerID: $draft.payerID, defaultPayer: "Driver")
                Section("Equipment") {
                    Toggle("Ski rack", isOn: $draft.hasSkiRack)
                    Toggle("Snow Chains", isOn: Binding(
                        get: { draft.hasSnowChains ?? false },
                        set: { draft.hasSnowChains = $0 }
                    ))
                }
                if !isNew {
                    Button("Remove Rental Car", role: .destructive) { finish(with: nil) }
                }
            }
            .peakTripList()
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
