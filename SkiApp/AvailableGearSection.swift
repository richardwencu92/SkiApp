import SwiftUI

struct AvailableGearSection: View {
    let trip: SkiTrip
    let onSave: ([TripGearOffer]) -> Bool

    @AppStorage("displayName") private var displayName = ""
    @State private var isAdding = false
    @State private var showSaveError = false

    private var offers: [TripGearOffer] { trip.gearOffers ?? [] }

    private var people: [GearPerson] {
        [GearPerson(id: trip.id, name: displayName.trimmingCharacters(in: .whitespacesAndNewlines))]
            + (trip.participants ?? []).map { GearPerson(id: $0.id, name: $0.name) }
    }

    var body: some View {
        Section {
            if offers.isEmpty {
                Text("No spare gear listed yet.")
                    .foregroundStyle(.secondary)
            }

            ForEach(offers) { offer in
                offerRow(offer)
            }

            Button("Offer Gear", systemImage: "plus.circle") {
                isAdding = true
            }
        } header: {
            Text("Available Gear")
        } footer: {
            Text("Offers and claims are saved on this device.")
        }
        .sheet(isPresented: $isAdding) {
            GearOfferForm(people: people, defaultLender: trip.id) { offer in
                onSave(offers + [offer])
            }
        }
        .alert("Couldn’t Save Gear Claim", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func offerRow(_ offer: TripGearOffer) -> some View {
        let eligiblePeople = people.filter { $0.id != offer.offeredBy }

        return VStack(alignment: .leading, spacing: 6) {
            Label(offer.item, systemImage: "shippingbox")
                .font(.headline)
            Text("Offered by \(personName(offer.offeredBy))")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !offer.details.isEmpty {
                Text(offer.details)
            }

            if let claimant = offer.claimedBy {
                Text("Claimed by \(personName(claimant))")
                    .font(.subheadline.weight(.medium))
                Button("Release Claim") {
                    updateClaim(for: offer.id, claimant: nil)
                }
                .buttonStyle(.borderless)
            } else if eligiblePeople.isEmpty {
                Text("Add another participant to try claiming gear.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Menu("Claim Gear", systemImage: "hand.raised") {
                    ForEach(eligiblePeople) { person in
                        Button {
                            updateClaim(for: offer.id, claimant: person.id)
                        } label: {
                            person.label
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func personName(_ id: UUID) -> Text {
        people.first { $0.id == id }?.label ?? Text("Unknown participant")
    }

    private func updateClaim(for id: UUID, claimant: UUID?) {
        var updated = offers
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        updated[index].claimedBy = claimant
        showSaveError = !onSave(updated)
    }
}

private struct GearPerson: Identifiable {
    let id: UUID
    let name: String

    var label: Text { name.isEmpty ? Text("You") : Text(verbatim: name) }
}

private struct GearOfferForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item = ""
    @State private var details = ""
    @State private var lender: UUID
    @State private var showSaveError = false

    let people: [GearPerson]
    let onSave: (TripGearOffer) -> Bool

    init(people: [GearPerson], defaultLender: UUID, onSave: @escaping (TripGearOffer) -> Bool) {
        self.people = people
        self.onSave = onSave
        _lender = State(initialValue: defaultLender)
    }

    private var itemName: String { item.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Gear name", text: $item)
                TextField("Size or other details", text: $details, axis: .vertical)
                Picker("Offered by", selection: $lender) {
                    ForEach(people) { person in
                        person.label.tag(person.id)
                    }
                }
            }
            .navigationTitle("Offer Gear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let offer = TripGearOffer(
                            item: itemName,
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines),
                            offeredBy: lender
                        )
                        if onSave(offer) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(itemName.isEmpty)
                }
            }
            .alert("Couldn’t Save Gear Offer", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
