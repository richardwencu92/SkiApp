import SwiftUI

struct TripGearList<Checklist: View>: View {
    let trip: SkiTrip
    let onSave: ([TripGearOffer]) -> Bool
    @ViewBuilder let checklist: () -> Checklist

    @Environment(\.sharedPlanningAccess) private var access
    @Environment(\.locale) private var locale
    @EnvironmentObject private var account: GoogleAccount
    @State private var editor: GearOfferEditor?
    @State private var showSaveError = false
    @State private var offerToDelete: TripGearOffer?
    @AppStorage(FirstRunTip.Topic.gearShare.storageKey) private var dismissedGearShareTip = false

    private var offers: [TripGearOffer] { trip.gearOffers ?? [] }

    private var people: [GearPerson] {
        [GearPerson(id: trip.id, name: account.effectiveDisplayName)]
            + (trip.participants ?? []).map { GearPerson(id: $0.id, name: $0.name) }
    }

    var body: some View {
        List {
            availableGearSection
            checklist()
        }
        .peakTripList()
        .sheet(item: $editor) { editor in
            GearOfferForm(people: people.filter { access == nil ? canManage($0.id) : $0.id == trip.id }, defaultLender: trip.id, existing: editor.offer, locale: locale) { offer in
                guard let existing = editor.offer else { return onSave(offers + [offer]) }
                guard let index = offers.firstIndex(where: { $0.id == existing.id }),
                      canManage(offers[index].offeredBy) else { return false }
                var revised = offers
                var updated = offer
                updated.claimedBy = revised[index].claimedBy
                revised[index] = updated
                return onSave(revised)
            }
            .presentationDetents([.large])
        }
        .alert("Couldn’t Update Gear Reservation", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
        .alert("Remove Gear Offer?", isPresented: Binding(
            get: { offerToDelete != nil }, set: { if !$0 { offerToDelete = nil } }
        ), presenting: offerToDelete) { offer in
            Button("Cancel", role: .cancel) {}
            Button("Remove Gear Offer", role: .destructive) {
                guard let current = offers.first(where: { $0.id == offer.id }), canManage(current.offeredBy) else { return }
                showSaveError = !onSave(offers.filter { $0.id != current.id })
            }
        }
    }

    private var availableGearSection: some View {
        Section {
            if !dismissedGearShareTip {
                FirstRunTip(.gearShare)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if offers.isEmpty {
                Text("No spare gear listed yet.")
                    .foregroundStyle(.secondary)
            }

            ForEach(offers) { offer in
                offerRow(offer)
            }

            Button("Offer Gear", systemImage: "plus.circle") {
                editor = GearOfferEditor(offer: nil)
            }
        } header: {
            Text("Available Gear")
        } footer: {
            if access == nil {
                Text("Offers and claims are saved on this device.")
            }
        }
    }

    private func offerRow(_ offer: TripGearOffer) -> some View {
        let otherClaimants = people.filter { $0.id != trip.id && $0.id != offer.offeredBy && canManage($0.id) }

        return VStack(alignment: .leading, spacing: 6) {
            Label(offer.lendingDisplayName(locale: locale), systemImage: "shippingbox")
                .font(.headline)
            Text("Offered by \(personName(offer.offeredBy))")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !offer.details.isEmpty {
                Text(offer.details)
            }

            if access != nil && canManage(offer.offeredBy) {
                Button("Edit Gear Offer", systemImage: "pencil") {
                    editor = GearOfferEditor(offer: offer)
                }
                .buttonStyle(.borderless)
                Button("Remove Gear Offer", systemImage: "trash", role: .destructive) {
                    offerToDelete = offer
                }
                .buttonStyle(.borderless)
            }

            if let claimant = offer.claimedBy {
                Text("Claimed by \(personName(claimant))")
                    .font(.subheadline.weight(.medium))
                if canManage(claimant) {
                    Button("Return to Available Gear") {
                        updateClaim(for: offer.id, claimant: nil)
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                if offer.offeredBy != trip.id {
                    Button("Claim Gear", systemImage: "hand.raised") {
                        updateClaim(for: offer.id, claimant: trip.id)
                    }
                    .buttonStyle(.borderless)
                } else if otherClaimants.isEmpty && access == nil {
                    Text("Add another participant to try claiming gear.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !otherClaimants.isEmpty {
                    Menu("Claim for Someone Else", systemImage: "person.badge.plus") {
                        ForEach(otherClaimants) { person in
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
        }
        .padding(.vertical, 4)
    }

    private func canManage(_ id: UUID) -> Bool {
        access?.isOrganizer != false || id == trip.id
    }

    private func personName(_ id: UUID) -> Text {
        people.first { $0.id == id }?.label ?? Text("Unknown participant")
    }

    private func updateClaim(for id: UUID, claimant: UUID?) {
        var updated = offers
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        if let claimant {
            guard updated[index].claimedBy == nil, updated[index].offeredBy != claimant, canManage(claimant) else { return }
        }
        updated[index].claimedBy = claimant
        showSaveError = !onSave(updated)
    }
}

private struct GearOfferEditor: Identifiable {
    let offer: TripGearOffer?
    var id: UUID { offer?.id ?? draftID }
    private let draftID = UUID()
}

private struct GearPerson: Identifiable {
    let id: UUID
    let name: String

    var label: Text { name.isEmpty ? Text("You") : Text(verbatim: name) }
}

private struct GearOfferForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: String?
    @State private var details = ""
    @State private var lender: UUID
    @State private var showSaveError = false

    let people: [GearPerson]
    let existing: TripGearOffer?
    let onSave: (TripGearOffer) -> Bool
    private let existingTitle: String?
    private static let choices = TripGearItem.shareable.flatMap(\.lendingTitles)

    init(people: [GearPerson], defaultLender: UUID, existing: TripGearOffer?, locale: Locale, onSave: @escaping (TripGearOffer) -> Bool) {
        self.people = people
        self.onSave = onSave
        self.existing = existing
        let title = existing?.lendingTitle(locale: locale)
        existingTitle = title
        _item = State(initialValue: title)
        _details = State(initialValue: existing?.details ?? "")
        _lender = State(initialValue: existing?.offeredBy ?? defaultLender)
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Gear", selection: $item) {
                    if let existingTitle, !Self.choices.contains(existingTitle) {
                        Text(LocalizedStringKey(existingTitle)).tag(Optional(existingTitle))
                    } else if existing == nil {
                        Text("Select gear").tag(nil as String?)
                    }
                    ForEach(Self.choices, id: \.self) { option in
                        Text(LocalizedStringKey(option)).tag(Optional(option))
                    }
                }
                .pickerStyle(.menu)
                TextField("Size or other details", text: $details, axis: .vertical)
                    .peakInputBox()
                    .keyboardDoneToolbar()
                if existing == nil {
                    if people.count == 1, let person = people.first {
                        LabeledContent("Offered by") { person.label }
                    } else {
                        Picker("Offered by", selection: $lender) {
                            ForEach(people) { person in
                                person.label.tag(person.id)
                            }
                        }
                    }
                }
            }
            .peakTripList()
            .navigationTitle(existing == nil ? Text("Offer Gear") : Text("Edit Gear Offer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let item, !item.isEmpty else { return }
                        var offer = existing ?? TripGearOffer(item: "", details: "", offeredBy: lender)
                        if item != existingTitle {
                            offer.item = item
                            offer.checklistItem = TripGearItem.shareable.first { $0.lendingTitles.contains(item) }
                        }
                        offer.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        if onSave(offer) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(item?.isEmpty != false)
                }
            }
            .alert("Couldn’t Save Gear Offer", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
