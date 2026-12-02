import SwiftUI

struct TripDetailView: View {
    @Environment(\.locale) private var locale
    @AppStorage("displayName") private var displayName = ""
    @State private var trip: SkiTrip
    let onSaveTrip: (SkiTrip) -> Bool

    @State private var selectedSection: TripSection = .event
    @State private var showAddParticipant = false
    @State private var showEditTrip = false
    @State private var participantName = ""
    @State private var showSaveError = false

    init(trip: SkiTrip, onSaveTrip: @escaping (SkiTrip) -> Bool) {
        _trip = State(initialValue: trip)
        self.onSaveTrip = onSaveTrip
    }

    private var participants: [TripParticipant] { trip.participants ?? [] }
    private var organizerLevel: SkiLevel? { trip.organizerLevel }

    private var goingCount: Int { 1 + participants.filter { $0.status == .going }.count }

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
            sectionSelector
        }
    }

    private var sectionSelector: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                ForEach(TripSection.allCases) { section in
                    Button {
                        selectedSection = section
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: section.icon)
                                .font(.body)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(section.rawValue))
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(selectedSection == section ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
                }
            }
        }
        .background(.bar)
    }

    private var eventPage: some View {
        List {
            tripHeader
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            Section("Trip Details") {
                Label(trip.resort, systemImage: "mountain.2")
                Label(trip.dateLabel(locale: locale), systemImage: "calendar")
            }

            if isBreckenridge {
                BreckenridgeSnowView()
            } else {
                Section("Snow Forecast") {
                    Label("Forecasts are currently available for Breckenridge trips.", systemImage: "snowflake")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent {
                    Text("Organizer")
                } label: {
                    ParticipantSkiLevel(name: displayName.trimmingCharacters(in: .whitespacesAndNewlines), level: organizerLevel) { level in
                        save(participants, organizerLevel: level)
                    }
                }

                ForEach(participants) { participant in
                    LabeledContent {
                        Menu {
                            ForEach(TripParticipant.RSVP.allCases, id: \.self) { status in
                                Button {
                                    updateParticipant(participant.id) { $0.status = status }
                                } label: {
                                    if status == participant.status {
                                        Label(LocalizedStringKey(status.rawValue), systemImage: "checkmark")
                                    } else {
                                        Text(LocalizedStringKey(status.rawValue))
                                    }
                                }
                            }
                        } label: {
                            Text(LocalizedStringKey(participant.status.rawValue))
                        }
                        .accessibilityLabel("\(participant.name), \(participant.status.rawValue)")
                        .accessibilityHint("Change RSVP")
                    } label: {
                        ParticipantSkiLevel(name: participant.name, level: participant.skiLevel) { level in
                            updateParticipant(participant.id) { $0.skiLevel = level }
                        }
                    }
                }

                Button("Add Participant", systemImage: "person.badge.plus") {
                    participantName = ""
                    showAddParticipant = true
                }
                .buttonStyle(.borderless)

                ShareLink(item: trip.invitation, subject: Text(trip.name)) {
                    Label("Invite People", systemImage: "square.and.arrow.up")
                }
            } header: {
                HStack {
                    Text("Participants")
                    Spacer()
                    Text("\(goingCount) going")
                }
            }

            if !trip.notes.isEmpty {
                Section("Notes") {
                    Text(trip.notes)
                }
            }
        }
        .alert("Add Participant", isPresented: $showAddParticipant) {
            TextField("Name", text: $participantName)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = participantName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                save(participants + [TripParticipant(name: name)], organizerLevel: organizerLevel)
            }
        } message: {
            Text("Add a guest to track their RSVP.")
        }
        .alert("Couldn’t Save Participants", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private var isBreckenridge: Bool {
        let resort = trip.resort.lowercased().split { !$0.isLetter }
        return resort.contains("breckenridge") || resort.contains("breck")
    }

    @ViewBuilder
    private var tripHeader: some View {
        if let photo = UIImage(named: "Breckenridge.jpg") {
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geometry in
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityLabel("Breckenridge Ski Resort viewed from town")
                }
                .frame(height: 176)
                .clipShape(.rect(cornerRadius: 20))

                if !isBreckenridge {
                    Text("Breckenridge · Sample cover photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 5) {
                    Link("Photo by Jasen Miller", destination: URL(string: "https://commons.wikimedia.org/wiki/File:Breckenridge_Ski_Resort_from_town.jpg")!)
                    Text("·")
                    Link("CC BY 2.0", destination: URL(string: "https://creativecommons.org/licenses/by/2.0/")!)
                    Text("· Cropped to fit")
                }
                .font(.caption2)
            }
        } else {
            Image(systemName: "mountain.2.fill")
                .font(.system(size: 60, weight: .light))
                .foregroundStyle(Color.blue.opacity(0.65))
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .background {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.23), Color.cyan.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .clipShape(.rect(cornerRadius: 20))
                .accessibilityHidden(true)
        }
    }

    private func updateParticipant(
        _ participantID: TripParticipant.ID,
        change: (inout TripParticipant) -> Void
    ) {
        var updated = participants
        guard let index = updated.firstIndex(where: { $0.id == participantID }) else { return }
        change(&updated[index])
        save(updated, organizerLevel: organizerLevel)
    }

    private func save(_ updated: [TripParticipant], organizerLevel: SkiLevel?) {
        var revisedTrip = trip
        revisedTrip.participants = updated
        revisedTrip.organizerLevel = organizerLevel
        showSaveError = !persistTrip(revisedTrip)
    }

    private func persistTrip(_ revisedTrip: SkiTrip) -> Bool {
        guard onSaveTrip(revisedTrip) else { return false }
        trip = revisedTrip
        return true
    }
}

private struct ParticipantSkiLevel: View {
    let name: String
    let level: SkiLevel?
    let onChange: (SkiLevel?) -> Void
    @State private var isPicking = false

    var body: some View {
        HStack(spacing: 4) {
            if name.isEmpty { Text("You") } else { Text(name) }
            Button {
                isPicking = true
            } label: {
                SkiLevelSymbol(level: level)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(name), ski level")
            .accessibilityValue(Text(LocalizedStringKey(level?.title ?? "Not set")))
            .accessibilityHint("Change ski level")
        }
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                List {
                    ForEach(SkiLevel.allCases, id: \.self) { option in
                        Button {
                            select(option)
                        } label: {
                            HStack(spacing: 12) {
                                SkiLevelSymbol(level: option)
                                Text(LocalizedStringKey(option.title))
                                Spacer()
                                if option == level {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                        .accessibilityAddTraits(option == level ? .isSelected : [])
                    }

                    if level != nil {
                        Button("Clear Level") { select(nil) }
                    }
                }
                .navigationTitle(name.isEmpty ? Text("Your Ski Level") : Text("\(name)’s Ski Level"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { isPicking = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func select(_ level: SkiLevel?) {
        isPicking = false
        onChange(level)
    }
}

private struct SkiLevelSymbol: View {
    let level: SkiLevel?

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
        .frame(width: 28, height: 28)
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
