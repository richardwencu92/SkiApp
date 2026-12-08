import SwiftUI

struct TripDetailView: View {
    @Environment(\.locale) private var locale
    @AppStorage("profileSkiingLevel") private var profileSkiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var profileSnowboardingLevel: String?
    @EnvironmentObject private var account: GoogleAccount
    @State private var trip: SkiTrip
    let onSaveTrip: (SkiTrip) -> Bool
    let onDeleteTrip: (SkiTrip.ID) -> Bool

    @State private var selectedSection: TripSection = .event
    @State private var showAddParticipant = false
    @State private var confirmDeletion = false
    @State private var showDeleteError = false
    @State private var showEditTrip = false
    @State private var showParticipantCosts = false
    @State private var participantName = ""
    @State private var showSaveError = false

    init(
        trip: SkiTrip,
        onSaveTrip: @escaping (SkiTrip) -> Bool,
        onDeleteTrip: @escaping (SkiTrip.ID) -> Bool
    ) {
        _trip = State(initialValue: trip)
        self.onSaveTrip = onSaveTrip
        self.onDeleteTrip = onDeleteTrip
    }

    private var participants: [TripParticipant] { trip.participants ?? [] }

    private var totalCost: Decimal? {
        let costs = [trip.lodging?.costCents] + (trip.rentals ?? []).map(\.costCents)
        return TripCost.total(costs.compactMap { $0 })
    }

    private var individualCost: Decimal? {
        totalCost.flatMap { TripCost.perPerson(total: $0, headcount: trip.capacity) }
    }

    var body: some View {
        Group {
            switch selectedSection {
            case .event:
                eventPage
            case .travel:
                TripTravelView(trip: trip) { participantID, flights in
                    var updated = trip
                    updated.flights = (updated.flights ?? [:]).merging([participantID: flights]) { _, new in new }
                    return persistTrip(updated)
                }
            case .rentalCar:
                TripRentalCarView(trip: trip) { rentals in
                    var updated = trip
                    updated.rentals = rentals
                    return persistTrip(updated)
                }
            case .lodging:
                TripLodgingView(trip: trip) { lodging in
                    var updated = trip
                    updated.lodging = lodging
                    return persistTrip(updated)
                }
            case .gear:
                TripGearView(trip: trip) { offers in
                    var updated = trip
                    updated.gearOffers = offers
                    return persistTrip(updated)
                }
            }
        }
        .navigationTitle(trip.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileButton()
            }
            if selectedSection == .event {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { showEditTrip = true }
                }
            }
        }
        .sheet(isPresented: $showEditTrip) {
            TripFormView(trip: trip, onSave: persistTrip)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TripSectionSelector(selectedSection: $selectedSection)
        }
    }

    private var eventPage: some View {
        List {
            TripCoverView(resort: trip.resort, isBreckenridge: trip.isBreckenridge)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            Section {
                ResortDetailRows(resort: trip.resort)
                Label(trip.dateLabel(locale: locale), systemImage: "calendar")
                TripCostDisclosure(estimate: individualCost) {
                    costRow("Estimated Total", amount: totalCost, icon: "dollarsign.circle")
                    Button("Preview Participant Costs") { showParticipantCosts = true }
                        .buttonStyle(.borderless)
                }
                AddTripToCalendarButton(trip: trip)
                ResortSnowForecastView(resort: trip.resort, startDate: trip.startDate, endDate: trip.endDate)
                    .id(trip.resort)
            }

            Section {
                LabeledContent {
                    Text("Organizer")
                } label: {
                    ParticipantSportBadge(
                        name: account.effectiveDisplayName,
                        skiing: SkiLevel(rawValue: profileSkiingLevel ?? ""),
                        snowboarding: SkiLevel(rawValue: profileSnowboardingLevel ?? ""),
                        legacyLevel: profileSkiingLevel == nil && profileSnowboardingLevel == nil ? trip.organizerLevel : nil,
                        allowsEditing: true
                    ) {
                        ProfileSettingsView()
                    }
                }

                ForEach(participants) { participant in
                    LabeledContent {
                        Menu {
                            ForEach(TripParticipant.RSVP.choices, id: \.self) { status in
                                Button {
                                    updateParticipant(participant.id) { $0.status = status }
                                } label: {
                                    if status == participant.status {
                                        Label(LocalizedStringKey(status.title), systemImage: "checkmark")
                                    } else {
                                        Text(LocalizedStringKey(status.title))
                                    }
                                }
                            }
                        } label: {
                            Text(LocalizedStringKey(participant.status.title))
                        }
                        .accessibilityLabel("\(participant.name), \(participant.status.title)")
                        .accessibilityHint("Change RSVP")
                    } label: {
                        ParticipantSportBadge(
                            name: participant.name,
                            skiing: SkiLevel(rawValue: participant.skiingLevel ?? ""),
                            snowboarding: SkiLevel(rawValue: participant.snowboardingLevel ?? ""),
                            legacyLevel: participant.skiingLevel == nil && participant.snowboardingLevel == nil ? participant.skiLevel : nil
                        ) {
                            ParticipantSportsForm(participant: participant) { skiing, snowboarding in
                                updateParticipant(participant.id) {
                                    $0.skiingLevel = skiing
                                    $0.snowboardingLevel = snowboarding
                                }
                            }
                        }
                    }
                }

                Button("Add Participant", systemImage: "person.badge.plus") {
                    participantName = ""
                    showAddParticipant = true
                }
                .buttonStyle(.borderless)

                ShareLink(item: trip.invitation, subject: Text(trip.name)) {
                    Label("Share Trip Details", systemImage: "square.and.arrow.up")
                }
            } header: {
                HStack {
                    Text("Participants")
                    Spacer()
                    Text("\(trip.goingCount) going")
                }
            }

            if !trip.notes.isEmpty {
                Section("Notes") {
                    Text(trip.notes)
                }
            }

            Section {
                Button(role: .destructive) {
                    confirmDeletion = true
                } label: {
                    Label("Delete Trip", systemImage: "trash")
                }
            }
        }
        .peakTripList()
        .sheet(isPresented: $showParticipantCosts) {
            NavigationStack {
                List {
                    costRow("Estimated Per Person", amount: individualCost, icon: "person.crop.circle")
                }
                .peakPageBackground()
                .navigationTitle("Participant Cost Preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showParticipantCosts = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Delete Trip?", isPresented: $confirmDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Trip", role: .destructive) {
                showDeleteError = !onDeleteTrip(trip.id)
            }
        } message: {
            Text("This removes the trip and its details from this device.")
        }
        .alert("Couldn’t Delete Trip", isPresented: $showDeleteError) {
            Button("OK", role: .cancel) {}
        }
        .alert("Add Participant", isPresented: $showAddParticipant) {
            TextField("Name", text: $participantName)
                .submitLabel(.done)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = participantName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                save(participants + [TripParticipant(name: name)])
            }
        } message: {
            Text("Add a guest to track their RSVP.")
        }
        .alert("Couldn’t Save Participants", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func costRow(_ title: LocalizedStringKey, amount: Decimal?, icon: String) -> some View {
        LabeledContent {
            if let amount {
                Text(amount.formatted(TripCost.displayFormat(locale: locale)))
            } else {
                Text("Not set")
            }
        } label: {
            Label(title, systemImage: icon)
        }
    }

    private func updateParticipant(
        _ participantID: TripParticipant.ID,
        change: (inout TripParticipant) -> Void
    ) {
        var updated = participants
        guard let index = updated.firstIndex(where: { $0.id == participantID }) else { return }
        change(&updated[index])
        save(updated)
    }

    private func save(_ updated: [TripParticipant]) {
        var revisedTrip = trip
        revisedTrip.participants = updated
        showSaveError = !persistTrip(revisedTrip)
    }

    private func persistTrip(_ revisedTrip: SkiTrip) -> Bool {
        guard onSaveTrip(revisedTrip) else { return false }
        trip = revisedTrip
        return true
    }
}

struct ParticipantSportBadge<Editor: View>: View {
    let name: String
    let skiing: SkiLevel?
    let snowboarding: SkiLevel?
    let legacyLevel: SkiLevel?
    var allowsEditing = true
    @ViewBuilder let editor: () -> Editor
    @State private var isEditing = false

    private var level: SkiLevel? {
        SkiLevel.highest(of: skiing, and: snowboarding) ?? legacyLevel
    }

    var body: some View {
        HStack(spacing: 4) {
            if name.isEmpty { Text("You") } else { Text(name) }
            if skiing != nil {
                Image(systemName: "figure.skiing.downhill")
                    .accessibilityLabel("Skiing")
            }
            if snowboarding != nil {
                Image(systemName: "figure.snowboarding")
                    .accessibilityLabel("Snowboarding")
            }
            if allowsEditing {
                Button {
                    isEditing = true
                } label: {
                    levelSymbol
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Sport Levels")
                .accessibilityValue(Text(LocalizedStringKey(level?.title ?? "Not set")))
                .accessibilityHint("Edit sport levels")
            } else if level != nil {
                HStack { levelSymbol }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(LocalizedStringKey(level?.title ?? "Not set")))
            }
        }
        .sheet(isPresented: $isEditing, content: editor)
    }

    private var levelSymbol: some View {
        SkiLevelSymbol(level: level)
    }
}

private struct ParticipantSportsForm: View {
    let participant: TripParticipant
    let onSave: (String?, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var skiing: String?
    @State private var snowboarding: String?

    init(participant: TripParticipant, onSave: @escaping (String?, String?) -> Void) {
        self.participant = participant
        self.onSave = onSave
        _skiing = State(initialValue: participant.skiingLevel ?? participant.skiLevel?.rawValue ?? "")
        _snowboarding = State(initialValue: participant.snowboardingLevel ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                SportLevelPicker(title: "Skiing Level", selection: $skiing)
                SportLevelPicker(title: "Snowboarding Level", selection: $snowboarding)
            }
            .peakPageBackground()
            .navigationTitle(participant.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(skiing, snowboarding)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SkiLevelSymbol: View {
    let level: SkiLevel?
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let level,
               let url = Bundle.main.url(forResource: level.iconFileName, withExtension: "png", subdirectory: "TrailIcons")
                    ?? Bundle.main.url(forResource: level.iconFileName, withExtension: "png"),
               let icon = UIImage(contentsOfFile: url.path) {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFit()
                    .background(.white, in: .rect(cornerRadius: 4))
            } else {
                Image(systemName: "circle.dashed")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension SkiLevel {
    var iconFileName: String {
        switch self {
        case .greenCircle: "green_circle"
        case .blueSquare: "blue_square"
        case .blackDiamond: "black_diamond"
        case .doubleBlackDiamond: "double_black_diamond"
        }
    }
}
