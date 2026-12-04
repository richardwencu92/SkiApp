import SwiftUI

struct ContentView: View {
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var account: GoogleAccount
    @StateObject private var sharedFeed = SharedTripFeed()
    @AppStorage("skiTrips") private var savedTrips = Data()
    @State private var isCreatingTrip = false
    @State private var isShowingCalendar = false
    @State private var showingPastTrips = false
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var tripPath: [TripDestination] = []
    @State private var didChooseLaunchTrip = false
    @State private var inviteLink: TripInviteLink?
    @State private var joinedTripID: String?

    private var trips: [SkiTrip] {
        let decoded = (try? JSONDecoder().decode([SkiTrip].self, from: savedTrips)) ?? []
        return decoded.sorted { $0.startDate < $1.startDate }
    }

    var body: some View {
        let sharedTrips = sharedFeed.trips
        let sortedTrips = (trips + sharedTrips.map(\.preview)).sorted { $0.startDate < $1.startDate }
        let upcoming = sortedTrips.filter { $0.endDate >= today }
        let past = sortedTrips.filter { $0.endDate < today }.sorted { $0.endDate > $1.endDate }
        let sharedCounts = Dictionary(sharedTrips.map { ($0.previewID, $0.memberIDs.count) }, uniquingKeysWith: { first, _ in first })
        return NavigationStack(path: $tripPath) {
            List {
                Section {
                    HomeProfileSummary()
                        .listRowBackground(PeakTheme.highlight)
                }

                Text("Upcoming Trips")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                if let error = sharedFeed.error {
                    Section {
                        Text(error).foregroundStyle(.secondary)
                        Button("Try Again") { sharedFeed.start(account.sharedTripStore) }
                    }
                }

                if upcoming.isEmpty && sharedFeed.loading && account.sharedTripStore != nil {
                    ProgressView()
                } else if upcoming.isEmpty {
                    ContentUnavailableView {
                        Label("No upcoming trips", systemImage: "mountain.2")
                    } description: {
                        Text("Pick a resort and dates, then invite your group.")
                    }
                    .listRowBackground(Color.clear)
                }

                ForEach(upcoming) { trip in
                    let expanded = trip.id == upcoming.first?.id
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            if expanded {
                                Group {
                                    if let shared = sharedTrips.first(where: { $0.previewID == trip.id }),
                                       let store = account.sharedTripStore {
                                        SharedTripCoverView(trip: shared, store: store, height: 145)
                                    } else {
                                        TripCoverView(resort: trip.resort, height: 145, isBreckenridge: trip.isBreckenridge)
                                    }
                                }
                                .buttonStyle(.borderless)
                            }
                            NavigationLink(value: TripDestination(id: trip.id)) {
                                tripPreview(trip, expanded: expanded, sharedMemberCount: sharedCounts[trip.id])
                            }
                            tripRole(for: trip.id)
                            if let shared = sharedTrips.first(where: { $0.previewID == trip.id }),
                               let store = account.sharedTripStore, shared.organizerID != store.userID {
                                TripHomeReminders(trip: shared, store: store)
                                    .id(store.userID)
                            }
                        }
                        .listRowBackground(expanded ? PeakTheme.highlight : Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }

                Section {
                    DisclosureGroup(isExpanded: $showingPastTrips) {
                        if past.isEmpty {
                            Text("No past trips yet.").foregroundStyle(.secondary)
                        }
                        ForEach(past) { trip in
                            VStack(alignment: .leading, spacing: 6) {
                                NavigationLink(value: TripDestination(id: trip.id)) {
                                    tripPreview(trip, expanded: false, sharedMemberCount: sharedCounts[trip.id])
                                }
                                tripRole(for: trip.id)
                            }
                        }
                    } label: {
                        Text("Past Trips").font(.headline)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(10)
            .peakPageBackground()
            .navigationDestination(for: TripDestination.self) { destination in
                if let trip = sharedTrips.first(where: { $0.previewID == destination.id }),
                   let store = account.sharedTripStore {
                    SharedTripDetail(trip: trip, store: store, initialSection: destination.section)
                } else if let trip = trips.first(where: { $0.id == destination.id }) {
                    TripDetailView(trip: trip, onSaveTrip: updateTrip, onDeleteTrip: deleteTrip)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Join or Create a Trip", systemImage: "plus") {
                        isCreatingTrip = true
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Trip Calendar", systemImage: "calendar") {
                        isShowingCalendar = true
                    }
                    .labelStyle(.iconOnly)
                    ProfileButton()
                }
            }
            .sheet(item: $inviteLink) { invite in
                TripInviteJoinView(invite: invite) { tripID in
                    joinedTripID = tripID
                    openJoinedTrip()
                }
            }
            .sheet(isPresented: $isCreatingTrip) {
                TripActionsView()
            }
            .sheet(isPresented: $isShowingCalendar) {
                TripCalendarView(trips: sortedTrips) { tripID in
                    isShowingCalendar = false
                    tripPath.append(TripDestination(id: tripID))
                }
            }
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL, let invite = TripInviteLink(url: url) else { return }
            didChooseLaunchTrip = true
            isCreatingTrip = false
            isShowingCalendar = false
            inviteLink = invite
        }
        .task(id: account.sharedTripStore?.userID) {
            tripPath.removeAll { path in sharedFeed.trips.contains { $0.previewID == path.id } }
            sharedFeed.start(account.sharedTripStore)
            if account.sharedTripStore == nil && !trips.isEmpty {
                chooseLaunchTrip(from: trips)
            }
        }
        .task(id: memberNameSync) {
            guard let sync = memberNameSync, let store = account.sharedTripStore else { return }
            await store.syncMemberName(tripIDs: sync.tripIDs)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = Calendar.current.startOfDay(for: .now)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { today = Calendar.current.startOfDay(for: .now) }
        }
        .onChange(of: sharedFeed.trips.map(\.previewID)) { previous, current in
            let removed = Set(previous).subtracting(current)
            tripPath.removeAll { removed.contains($0.id) }
            openJoinedTrip()
        }
        .onChange(of: sharedFeed.loading) {
            if !sharedFeed.loading, account.sharedTripStore != nil {
                chooseLaunchTrip(from: sortedTrips)
            }
        }
    }

    private struct MemberNameSync: Equatable {
        let userID: String
        let displayName: String
        let tripIDs: [String]
    }

    private var memberNameSync: MemberNameSync? {
        guard account.isDisplayNameReady, let store = account.sharedTripStore else { return nil }
        let ids = sharedFeed.trips.filter { $0.memberIDs.contains(store.userID) }.map(\.id).sorted()
        return MemberNameSync(userID: store.userID, displayName: store.displayName, tripIDs: ids)
    }

    private func openJoinedTrip() {
        guard let joinedTripID, let trip = sharedFeed.trips.first(where: { $0.id == joinedTripID }) else { return }
        tripPath = [TripDestination(id: trip.previewID)]
        self.joinedTripID = nil
    }

    private func chooseLaunchTrip(from trips: [SkiTrip]) {
        guard !didChooseLaunchTrip else { return }
        didChooseLaunchTrip = true
        if tripPath.isEmpty, !isCreatingTrip, let nextTrip = trips.first(where: { $0.endDate >= today }) {
            tripPath = [TripDestination(id: nextTrip.id)]
        }
    }

    @ViewBuilder
    private func tripRole(for id: SkiTrip.ID) -> some View {
        if let trip = sharedFeed.trips.first(where: { $0.previewID == id }),
           let store = account.sharedTripStore {
            if trip.organizerID == store.userID {
                Text("Host")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 4)
            } else {
                HomeTripRSVP(trip: trip, store: store)
                    .id(store.userID)
            }
        }
    }

    private func tripPreview(_ trip: SkiTrip, expanded: Bool, sharedMemberCount: Int?) -> some View {
        VStack(alignment: .leading, spacing: expanded ? 8 : 5) {
            Text(trip.name)
                .font(expanded ? .title3.weight(.semibold) : .headline)
            Text(ResortCatalog.region(for: trip.resort).map { "\(trip.resort), \($0)" } ?? trip.resort)
                .font(.subheadline)
            Text(trip.dateLabel(locale: locale))
                .font(.footnote)
                .foregroundStyle(.secondary)

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    Label {
                        if let sharedMemberCount {
                            Text("\(sharedMemberCount) participants")
                        } else {
                            Text("\(trip.goingCount) going")
                        }
                    } icon: {
                        Image(systemName: "person.2")
                    }

                    if let lodging = trip.lodging {
                        Label(lodging.name, systemImage: "bed.double")
                    }

                    if !trip.notes.isEmpty {
                        Label {
                            Text(trip.notes)
                                .lineLimit(2)
                        } icon: {
                            Image(systemName: "note.text")
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            }
        }
        .padding(.vertical, expanded ? 8 : 4)
    }

    private func updateTrip(_ trip: SkiTrip) -> Bool {
        do {
            var existing = try JSONDecoder().decode([SkiTrip].self, from: savedTrips)
            guard let index = existing.firstIndex(where: { $0.id == trip.id }) else {
                return false
            }
            existing[index] = trip
            savedTrips = try JSONEncoder().encode(existing)
            return true
        } catch {
            return false
        }
    }

    private func deleteTrip(_ tripID: SkiTrip.ID) -> Bool {
        do {
            let existing = try JSONDecoder().decode([SkiTrip].self, from: savedTrips)
            let remaining = try JSONEncoder().encode(existing.filter { $0.id != tripID })
            tripPath.removeAll { $0.id == tripID }
            savedTrips = remaining
            return true
        } catch {
            return false
        }
    }
}

struct TripFormView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SkiTrip
    @State private var showSaveError = false

    private let isEditing: Bool
    let onSave: (SkiTrip) -> Bool

    init(trip: SkiTrip? = nil, onSave: @escaping (SkiTrip) -> Bool) {
        let today = Calendar.current.startOfDay(for: .now)
        _draft = State(initialValue: trip ?? SkiTrip(name: "", resort: "", startDate: today, endDate: today, notes: ""))
        isEditing = trip != nil
        self.onSave = onSave
    }

    private var trimmedDraft: SkiTrip {
        var trip = draft
        trip.name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.resort = trip.resort.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.notes = trip.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return trip
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Trip Details") {
                    TextField("Trip name", text: $draft.name)
                    ResortField(resort: $draft.resort)
                    Stepper(value: Binding(
                        get: { draft.capacity ?? 0 },
                        set: { draft.capacity = $0 == 0 ? nil : $0 }
                    ), in: 0...Int.max) {
                        LabeledContent("Trip Capacity") {
                            if let capacity = draft.capacity { Text(capacity, format: .number) }
                            else { Text("No limit set") }
                        }
                    }
                }

                if !isEditing {
                    Section("Dates") {
                        TripDateRangeField(start: $draft.startDate, end: $draft.endDate)
                    }
                }

                Section("Notes") {
                    TextField("Meeting spot, lodging, or other details", text: $draft.notes, axis: .vertical)
                }
            }
            .peakPageBackground()
            .navigationTitle(Text(isEditing ? "Edit Trip" : "New Ski Trip"))
            .navigationBarTitleDisplayMode(.inline)
            .alert("Couldn’t Save Trip", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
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
                    .disabled(trimmedDraft.name.isEmpty || trimmedDraft.resort.isEmpty || draft.endDate < draft.startDate)
                }
            }
        }
    }
}
