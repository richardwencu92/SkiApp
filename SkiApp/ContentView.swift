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
    @State private var pendingInviteLink: TripInviteLink?
    @State private var joinedTripID: String?
    @State private var pendingCreatedTrip: SharedTrip?
    @State private var createdTripPreview: SharedTrip?
    @AppStorage(FirstRunTip.Topic.welcome.storageKey) private var dismissedWelcome = false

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
                if !dismissedWelcome {
                    FirstRunTip(.welcome)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                Section {
                    HomeProfileSummary()
                        .listRowBackground(PeakTheme.forestSurface)
                }

                Label("Upcoming Trips", systemImage: "tree.fill")
                    .font(.headline)
                    .foregroundStyle(PeakTheme.pine)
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
                        if expanded {
                            upcomingTripContent(trip, expanded: true, sharedMemberCount: sharedCounts[trip.id])
                                .padding(16)
                                .background {
                                    Color.black.opacity(0.74)
                                        .mask {
                                            VStack(spacing: 0) {
                                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                                    .frame(height: 60)
                                                Color.black
                                            }
                                        }
                                        .padding(.top, -60)
                                        .allowsHitTesting(false)
                                }
                                .environment(\.colorScheme, .dark)
                                .padding(.top, 125)
                                .background {
                                    GeometryReader { geometry in
                                        homeTripCover(trip, height: geometry.size.height)
                                    }
                                }
                                .clipped()
                                .listRowInsets(EdgeInsets())
                                .listRowSeparator(.hidden)
                        } else {
                            upcomingTripContent(trip, expanded: false, sharedMemberCount: sharedCounts[trip.id])
                                .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        }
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
                let preview = createdTripPreview.flatMap { $0.previewID == destination.id ? $0 : nil }
                Group {
                    if let trip = sharedTrips.first(where: { $0.previewID == destination.id }) ?? preview,
                       let store = account.sharedTripStore {
                        SharedTripDetail(
                            trip: trip, store: store, initialSection: destination.section,
                            showsTripTabsTip: destination.showsTripTabsTip
                        )
                    } else if let trip = trips.first(where: { $0.id == destination.id }) {
                        TripDetailView(trip: trip, onSaveTrip: updateTrip, onDeleteTrip: deleteTrip)
                    }
                }
                .navigationBarBackButtonHidden(true)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back to Home", systemImage: "chevron.backward", action: returnHome)
                            .labelStyle(.iconOnly)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Join or Create a Trip", systemImage: "plus") {
                        dismissedWelcome = true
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
            .sheet(item: $inviteLink, onDismiss: presentPendingInvite) { invite in
                TripInviteJoinView(invite: invite) { tripID in
                    joinedTripID = tripID
                    openJoinedTrip()
                }
            }
            .sheet(isPresented: $isCreatingTrip, onDismiss: {
                openCreatedTrip()
                presentPendingInvite()
            }) {
                TripActionsView { trip in
                    didChooseLaunchTrip = true
                    pendingCreatedTrip = trip
                }
            }
            .sheet(isPresented: $isShowingCalendar, onDismiss: presentPendingInvite) {
                TripCalendarView(trips: sortedTrips) { tripID in
                    isShowingCalendar = false
                    tripPath.append(TripDestination(id: tripID))
                }
            }
        }
        .onOpenURL(perform: openURL)
        .task(id: account.sharedTripStore?.userID) {
            if pendingCreatedTrip?.organizerID != account.sharedTripStore?.userID {
                pendingCreatedTrip = nil
            }
            if let preview = createdTripPreview, preview.organizerID != account.sharedTripStore?.userID {
                tripPath.removeAll { $0.id == preview.previewID }
                createdTripPreview = nil
            }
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
            if let preview = createdTripPreview, current.contains(preview.previewID) {
                createdTripPreview = nil
            }
            tripPath.removeAll { removed.contains($0.id) }
            openJoinedTrip()
        }
        .onChange(of: sharedFeed.loading) {
            if !sharedFeed.loading, account.sharedTripStore != nil {
                chooseLaunchTrip(from: sortedTrips)
            }
        }
    }

    private func returnHome() {
        didChooseLaunchTrip = true
        tripPath.removeAll()
    }

    private func openURL(_ url: URL) {
        guard let invite = TripInviteLink(url: url) else {
            account.handle(url)
            return
        }

        didChooseLaunchTrip = true
        guard inviteLink?.id != invite.id else { return }
        pendingInviteLink = invite
        if isCreatingTrip || isShowingCalendar || inviteLink != nil {
            isCreatingTrip = false
            isShowingCalendar = false
            inviteLink = nil
        } else {
            presentPendingInvite()
        }
    }

    private func presentPendingInvite() {
        guard let pendingInviteLink else { return }
        self.pendingInviteLink = nil
        inviteLink = pendingInviteLink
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

    private func openCreatedTrip() {
        guard let trip = pendingCreatedTrip else { return }
        pendingCreatedTrip = nil
        if !sharedFeed.trips.contains(where: { $0.id == trip.id }) {
            createdTripPreview = trip
        }
        tripPath = [TripDestination(id: trip.previewID, showsTripTabsTip: true)]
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

    private func upcomingTripContent(_ trip: SkiTrip, expanded: Bool, sharedMemberCount: Int?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink(value: TripDestination(id: trip.id)) {
                tripPreview(trip, expanded: expanded, sharedMemberCount: sharedMemberCount)
            }
            tripRole(for: trip.id)
            if let shared = sharedFeed.trips.first(where: { $0.previewID == trip.id }),
               let store = account.sharedTripStore, shared.organizerID != store.userID {
                TripHomeReminders(trip: shared, store: store)
                    .id(store.userID)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func homeTripCover(_ trip: SkiTrip, height: CGFloat) -> some View {
        if let shared = sharedFeed.trips.first(where: { $0.previewID == trip.id }),
           let store = account.sharedTripStore {
            SharedTripCoverView(trip: shared, store: store, height: height, fillsCard: true)
        } else {
            TripCoverView(resort: trip.resort, height: height, isBreckenridge: trip.isBreckenridge, fillsCard: true)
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
                    TripCountStepper(value: Binding(
                        get: { draft.capacity ?? 0 },
                        set: { draft.capacity = $0 == 0 ? nil : $0 }
                    ), minimum: 0, maximum: TripCountLimit.capacity) {
                        LabeledContent("Max People") {
                            if let capacity = draft.capacity { Text(capacity, format: .number) }
                            else { Text("No limit") }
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
                        .keyboardDoneToolbar()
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
