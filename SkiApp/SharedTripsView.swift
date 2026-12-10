import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI
import UIKit

struct TripActionsView: View {
    let onCreated: (SharedTrip) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var account: GoogleAccount
    @State private var action: Action?
    @State private var completed = false

    private enum Action: String, Identifiable {
        case join, create

        var id: Self { self }
    }

    var body: some View {
        NavigationStack {
            List {
                Button("Join Trip", systemImage: "ticket") { action = .join }
                    .peakPanelRow(topRule: true)
                Button("Create Trip", systemImage: "plus") { action = .create }
                    .peakPanelRow()
            }
            .sheet(item: $action, onDismiss: {
                if completed { dismiss() }
            }) { action in
                if let store = account.sharedTripStore {
                    switch action {
                    case .join:
                        TripCodeForm(store: store, onJoined: { _ in completed = true })
                    case .create:
                        SharedTripForm(store: store) { trip in
                            completed = true
                            onCreated(trip)
                        }
                    }
                } else {
                    signInPrompt(for: action)
                }
            }
            .peakTripList()
            .navigationTitle("Join or Create a Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func signInPrompt(for action: Action) -> some View {
        NavigationStack {
            ContentUnavailableView {
                Label(action == .join ? "Join Trip" : "Create Trip", systemImage: "person.crop.circle")
            } description: {
                Text("Sign in with Google to create or join a shared trip.")
            } actions: {
                Button("Sign in with Google") {
                    Task { await account.signIn() }
                }
                .buttonStyle(PeakPanelButtonStyle())
                .disabled(!account.isConfigured || account.isSigningIn)
            }
            .peakPageBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { self.action = nil }
                }
            }
            .alert("Couldn’t Complete Google Sign-In", isPresented: $account.showError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

extension GoogleAccount {
    var sharedTripStore: SharedTripStore? {
        guard let user else { return nil }
        let name = effectiveDisplayName
        return SharedTripStore(userID: user.uid, displayName: name.isEmpty ? "Participant" : String(name.prefix(120)))
    }
}

@MainActor
final class SharedTripFeed: ObservableObject {
    @Published private(set) var trips: [SharedTrip] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = true

    private var listener: ListenerRegistration?

    private var userID: String?

    func start(_ store: SharedTripStore?) {
        listener?.remove()
        listener = nil
        if store?.userID != userID { trips = [] }
        userID = store?.userID
        guard let store else {
            loading = false
            error = nil
            return
        }
        loading = true
        error = nil
        listener = store.watchTrips { [weak self] result in
            Task { @MainActor in
                guard let self, self.userID == store.userID else { return }
                self.loading = false
                switch result {
                case .success(let trips): self.trips = trips
                case .failure(let error): self.error = error.localizedDescription
                }
            }
        }
    }

    deinit { listener?.remove() }
}

struct SharedTripDetail: View {
    let trip: SharedTrip
    let store: SharedTripStore
    @Environment(\.locale) private var locale
    @State private var creatingTextInvite = false
    @State private var choosingInviteContact = false
    @State private var textInvite: InviteTextDraft?
    @State private var textInviteError = false
    @State private var inviteCopied = false

    @State private var members: [SharedTripMember] = []
    @State private var listener: ListenerRegistration?
    @State private var error: String?
    @State private var isEditing = false
    @State private var isInviting = false
    @State private var confirmingRemoval = false
    @State private var removingTrip = false
    @State private var removalError = false
    @State private var participantToRemove: SharedTripMember?
    @State private var removingParticipant = false
    @State private var selectedSection: TripSection
    @State private var planning = SharedTripPlanning()
    @State private var planningListener: ListenerRegistration?
    @State private var planningLoaded = false
    @State private var communalItems: [CommunalItem]?
    @State private var communalListener: ListenerRegistration?
    @State private var communalLoadFailed = false
    @State private var planningLoadFailed = false
    @State private var savingPlanning = false
    @State private var confirmingFinalization = false
    @State private var finalizingCosts = false
    @State private var finalizationError = false
    @State private var planningError = false
    @AppStorage("tripProfileStatuses") private var profileStatuses = Data()
    @AppStorage("profilePhoto") private var communalProfilePhoto = Data()
    @AppStorage("profilePhotoOwner") private var communalProfilePhotoOwner = ""
    @AppStorage("profileSkiingLevel") private var skiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var snowboardingLevel: String?

    private var personalSkiCosts: PersonalSkiCosts
    private let showsTripTabsTip: Bool
    @AppStorage(FirstRunTip.Topic.tripTabs.storageKey) private var dismissedTripTabs = false

    init(trip: SharedTrip, store: SharedTripStore, initialSection: TripSection = .event,
         showsTripTabsTip: Bool = false) {
        self.trip = trip
        self.store = store
        self.showsTripTabsTip = showsTripTabsTip
        personalSkiCosts = PersonalSkiCosts(checklistKey: "\(trip.id).\(store.userID)")
        _selectedSection = State(initialValue: initialSection)
    }

    private var canInvite: Bool { trip.memberIDs.contains(store.userID) }
    private var isOrganizer: Bool { store.userID == trip.organizerID }
    private var removalTitle: LocalizedStringKey { isOrganizer ? "Delete Trip" : "Leave Trip" }

    var body: some View {
        Group {
            if selectedSection == .event {
                eventPage
            } else if selectedSection == .expenses {
                SharedTripExpensesView(
                    trip: trip, members: members, store: store,
                    tripCharges: planningLoaded ? planning.expenseCharges(for: trip) : nil,
                    personalCost: personalExpenseCost
                ) {
                    expenseActions
                }
            } else if planningLoadFailed {
                ContentUnavailableView {
                    Label("Couldn’t Load Trip Plans", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Try Again") { startListeners() }
                }
                .peakPageBackground()
            } else if !planningLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .peakPageBackground()
            } else {
                planningPage
                    .disabled(savingPlanning)
            }
        }
        .navigationTitle(trip.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileButton()
            }
            if isOrganizer && selectedSection == .event {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                if showsTripTabsTip && !dismissedTripTabs {
                    FirstRunTip(.tripTabs)
                        .padding(.horizontal, 16)
                }
                TripSectionSelector(selectedSection: $selectedSection)
            }
        }
        .onAppear { AppTelemetry.tripTabOpened(selectedSection) }
        .onChange(of: selectedSection) {
            AppTelemetry.tripTabOpened(selectedSection)
            if showsTripTabsTip { dismissedTripTabs = true }
        }
        .sheet(isPresented: $isEditing) { SharedTripForm(store: store, trip: trip) }
        .sheet(isPresented: $isInviting) { TripCodeForm(store: store, trip: trip) }
        .inviteContactPicker(isPresented: $choosingInviteContact) { number in
            Task { await createTextInvite(recipient: number) }
        }
        .sheet(item: $textInvite) { invite in
            if InviteMessageComposer.canSendText {
                InviteMessageComposer(message: invite.message, recipient: invite.recipient)
                    .ignoresSafeArea()
            } else {
                NavigationStack {
                    List {
                        Text("Text messaging is unavailable on this device. You can still copy or share the invite code.")
                            .foregroundStyle(.secondary)
                        Text(invite.code)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                        Button("Copy Invite Code", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = invite.code
                        }
                        ShareLink(item: invite.message) {
                            Label("Share Invite Code", systemImage: "square.and.arrow.up")
                        }
                    }
                    .peakTripList()
                    .navigationTitle("Invite by Text")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { textInvite = nil }
                        }
                    }
                }
            }
        }
        .alert("Couldn’t Create Text Invite", isPresented: $textInviteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again.")
        }
        .alert("Invite Copied", isPresented: $inviteCopied) {
            Button("OK", role: .cancel) {}
        }
        .alert("Finalize Costs?", isPresented: $confirmingFinalization) {
            Button("Finalize Costs") { Task { await finalizeCosts() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save the car and lodging costs and split them among everyone currently in the trip, including the host.")
        }
        .alert("Couldn’t Finalize Costs", isPresented: $finalizationError) {
            Button("OK", role: .cancel) {}
        }
        .alert("Couldn’t Save Trip Plans", isPresented: $planningError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again. If someone else edited the trip, use the latest details.")
        }
        .alert("Delete Trip?", isPresented: Binding(
            get: { isOrganizer && confirmingRemoval },
            set: { confirmingRemoval = $0 }
        )) {
            Button("Delete Trip", role: .destructive) { Task { await removeTrip() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the trip for everyone and disables its invite codes.")
        }
        .confirmLeaveTrip(isPresented: Binding(
            get: { !isOrganizer && confirmingRemoval },
            set: { confirmingRemoval = $0 }
        )) { Task { await removeTrip() } }
        .alert(isOrganizer ? Text("Couldn’t Delete Trip") : Text("Couldn’t Leave Trip"), isPresented: $removalError) {
            Button("OK", role: .cancel) {}
        }
        .alert("Remove Participant?", isPresented: Binding(
            get: { participantToRemove != nil },
            set: { if !$0 { participantToRemove = nil } }
        ), presenting: participantToRemove) { member in
            Button("Remove", role: .destructive) { updateRSVP(.declined, for: member) }
            Button("Cancel", role: .cancel) {}
        } message: { member in
            Text("\(member.name) will be removed from the trip.")
        }
        .onAppear(perform: startListeners)
        .task(id: [skiingLevel, snowboardingLevel]) {
            try? await store.updateSportProfile(tripID: trip.id, skiing: skiingLevel, snowboarding: snowboardingLevel)
        }
        .onDisappear {
            listener?.remove()
            listener = nil
            planningListener?.remove()
            planningListener = nil
        }
    }

    private var planningPage: some View {
        let current = planning
        let data = current.tripViewData(trip, members: members, userID: store.userID, displayName: store.displayName)
        let access = SharedPlanningAccess(
            isOrganizer: isOrganizer,
            ownsLodging: current.lodging?.ownerID == store.userID,
            userID: store.userID,
            ownedRentalIDs: Set((current.cars[store.userID] ?? []).map(\.id)),
            lockedRentalDrivers: current.rentalDrivers(members: members, userID: store.userID, displayName: store.displayName),
            rentalDriverIDs: Set(current.driverUserIDs.map(SharedTripPlanning.personID)),
            payerOptions: members.filter { trip.memberIDs.contains($0.id) },
            displayName: store.displayName
        )
        return Group {
            switch selectedSection {
            case .event, .expenses:
                EmptyView()
            case .travel:
                TripRentalCarView(trip: data) { rentals in
                    var updated = current
                    updated.reviseCars(rentals, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                    let existingCount = current.cars[store.userID]?.count ?? 0
                    let newCount = updated.cars[store.userID]?.count ?? 0
                    guard newCount <= max(1, existingCount) else { return false }
                    return savePlanning(current) { $0 = updated }
                } flights: {
                    TripTravelView(trip: data, onDelete: { person in
                        saveFlights(nil, for: person, baseline: current)
                    }) { person, flights in
                        saveFlights(flights, for: person, baseline: current)
                    }
                }
            case .lodging:
                TripLodgingView(trip: data) { lodging in
                    guard lodging != nil || isOrganizer || access.ownsLodging else { return false }
                    return savePlanning(current) {
                        $0.reviseLodging(lodging, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                    }
                }
            case .gear:
                gearPage(data: data, baseline: current)
            }
        }
        .environment(\.sharedPlanningAccess, access)
    }

    private func gearPage(data: SkiTrip, baseline: SharedTripPlanning) -> some View {
        TripGearView(
            trip: data,
            checklistKey: "\(trip.id).\(store.userID)",
            onSaveOffers: { offers in
                savePlanning(baseline) {
                    $0.reviseGear(offers, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                }
            },
            communal: { communalSection }
        )
        .onAppear {
            watchCommunalItems()
            let key = TripHomeReminder.storageKey(tripID: trip.id, userID: store.userID)
            TripHomeReminder.clear(TripHomeReminder.gear.rawValue, key: key)
        }
        .onDisappear {
            communalListener?.remove()
            communalListener = nil
        }
    }

    private var communalSection: CommunalItemsSection {
        let retry: (() -> Void)? = communalLoadFailed ? { watchCommunalItems() } : nil
        let contributors = members.map {
            CommunalItemContributor(id: $0.id, name: $0.name, photo: $0.photoThumbnail ?? Data())
        }
        let localPhoto = communalProfilePhotoOwner.isEmpty || communalProfilePhotoOwner == store.userID
        let photo = localPhoto && !communalProfilePhoto.isEmpty
            ? communalProfilePhoto
            : members.first { $0.id == store.userID }?.photoThumbnail ?? Data()
        let contributor = CommunalItemContributor(id: store.userID, name: store.displayName, photo: photo)
        return CommunalItemsSection(items: communalItems, contributor: contributor, contributors: contributors, retry: retry) { change in
            try await store.saveCommunalItem(change, tripID: trip.id)
        }
    }

    @ViewBuilder
    private var goingAvatars: some View {
        let going = members.filter { $0.status == .going }
        if !going.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(going) { member in
                        memberAvatar(member)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Going")
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    private func memberAvatar(_ member: SharedTripMember) -> some View {
        SharedMemberAvatar(member: member, store: store, size: 32)
    }

    private func profileStatus(for member: SharedTripMember) -> String? {
        if member.id == store.userID,
           let localStatus = savedProfileStatus(for: member.id, in: profileStatuses) {
            return localStatus
        }
        return member.profileStatus
    }

    private var eventPage: some View {
        List {
            Section {
                SharedTripCoverView(trip: trip, store: store)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                goingAvatars
            }

            Section {
                ResortDetailRows(resort: trip.resort)
                Label {
                    Text(trip.preview.dateLabel(locale: locale))
                } icon: {
                    Image(systemName: "calendar")
                }
                LabeledContent("Max People") {
                    if let capacity = trip.capacity {
                        Text(capacity, format: .number)
                    } else {
                        Text("No limit")
                    }
                }
                if !trip.notes.isEmpty { Text(trip.notes) }
                AddTripToCalendarButton(trip: trip.preview)
                ResortSnowForecastView(resort: trip.resort, startDate: trip.startDate, endDate: trip.endDate)
            }

            Section("Participants") {
                ForEach(members) { member in
                    LabeledContent {
                        if member.id != trip.organizerID && (isOrganizer || member.id == store.userID) {
                            SharedRSVPMenu(status: member.status) { status in
                                if status == .declined {
                                    if isOrganizer { participantToRemove = member }
                                    else { confirmingRemoval = true }
                                } else {
                                    updateRSVP(status, for: member)
                                }
                            }
                            .disabled(removingParticipant)
                        } else {
                            Text(LocalizedStringKey(member.id == trip.organizerID ? "Host" : member.status.title))
                        }
                    } label: {
                        HStack(spacing: 8) {
                            memberAvatar(member)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                ParticipantSportBadge(
                                    name: member.id == store.userID ? store.displayName : member.name,
                                    skiing: SkiLevel(rawValue: member.skiingLevel ?? ""),
                                    snowboarding: SkiLevel(rawValue: member.snowboardingLevel ?? ""),
                                    legacyLevel: nil,
                                    allowsEditing: member.id == store.userID
                                ) { ProfileSettingsView() }
                                ProfileStatusBubble(status: profileStatus(for: member))
                            }
                        }
                    }
                }
            }

            Section {
                if canInvite {
                    Button("Invite by Email", systemImage: "envelope") { isInviting = true }
                        .disabled(creatingTextInvite)
                    Button("Invite by Text", systemImage: "message") {
                        if InviteMessageComposer.canSendText {
                            choosingInviteContact = true
                        } else {
                            Task { await createTextInvite() }
                        }
                    }
                    .disabled(creatingTextInvite)
                    Button("Copy Invite Link", systemImage: "doc.on.doc") {
                        Task { await createTextInvite(copyToClipboard: true) }
                    }
                    .disabled(creatingTextInvite)
                }

                Button(removalTitle, systemImage: isOrganizer ? "trash" : "rectangle.portrait.and.arrow.right", role: .destructive) {
                    confirmingRemoval = true
                }
                .disabled(removingTrip || creatingTextInvite || savingPlanning)
            } header: {
                Text("Trip Actions")
                    .font(PeakTheme.display(.subheadline))
                    .foregroundStyle(PeakTheme.action)
                    .padding(.top, 12)
            }

            if let error {
                Text(error).foregroundStyle(.secondary)
            }
        }
        .peakTripList()
    }

    private var personalExpenseCost: Decimal {
        personalSkiCosts.estimate(
            days: PersonalSkiCosts.skiDays(from: trip.startDate, to: trip.endDate),
            resort: trip.resort,
            excludingRentalGear: TripGearOffer.borrowedMask(
                for: SharedTripPlanning.personID(store.userID), in: planning.offers, locale: locale
            )
        )
    }

    @ViewBuilder
    private var expenseActions: some View {
        if isOrganizer, planningLoaded, !savingPlanning, !finalizingCosts,
           planning.lodging?.costCents != nil || planning.rentals.contains(where: { $0.costCents != nil }) {
            Button(trip.finalizedCosts == nil ? "Finalize Costs" : "Update Finalized Costs") {
                confirmingFinalization = true
            }
        }
    }

    private func finalizeCosts() async {
        guard isOrganizer, !finalizingCosts else { return }
        finalizingCosts = true
        defer { finalizingCosts = false }
        do {
            try await store.finalizeCosts(tripID: trip.id)
        } catch {
            finalizationError = true
        }
    }

    private func updateRSVP(_ status: SharedRSVP, for member: SharedTripMember) {
        if status == .declined { removingParticipant = true }
        Task {
            defer { if status == .declined { removingParticipant = false } }
            do {
                try await store.setRSVP(status, tripID: trip.id, memberID: member.id)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func removeTrip() async {
        guard !removingTrip else { return }
        removingTrip = true
        defer { removingTrip = false }
        do {
            if isOrganizer {
                try await store.delete(trip)
            } else {
                try await store.leave(tripID: trip.id)
            }
        } catch {
            removalError = true
        }
    }

    private func createTextInvite(copyToClipboard: Bool = false, recipient: String? = nil) async {
        guard canInvite, !creatingTextInvite else { return }
        creatingTextInvite = true
        defer { creatingTextInvite = false }
        do {
            let code = try await store.textInvite(tripID: trip.id)
            let message = tripInviteMessage(name: trip.name, code: code, locale: locale)
            if copyToClipboard {
                UIPasteboard.general.string = message
                inviteCopied = true
            } else {
                textInvite = InviteTextDraft(code: code, message: message, recipient: recipient)
            }
        } catch {
            textInviteError = true
        }
    }

    private func watchCommunalItems() {
        communalListener?.remove()
        communalLoadFailed = false
        communalListener = store.watchCommunalItems(tripID: trip.id) { result in
            Task { @MainActor in
                switch result {
                case .success(let items):
                    communalItems = items
                    communalLoadFailed = false
                case .failure:
                    communalLoadFailed = true
                }
            }
        }
    }

    private func startListeners() {
        listener?.remove()
        listener = store.watchMembers(tripID: trip.id) { result in
            Task { @MainActor in
                switch result {
                case .success(let members): self.members = members
                case .failure(let error): self.error = error.localizedDescription
                }
            }
        }
        planningListener?.remove()
        planningLoadFailed = false
        planningListener = store.watchPlanning(tripID: trip.id) { result in
            Task { @MainActor in
                switch result {
                case .success(let updated):
                    if !planningLoaded || updated.revision >= planning.revision {
                        planning = updated
                    }
                    planningLoaded = true
                    planningLoadFailed = false
                case .failure:
                    planningLoadFailed = true
                }
            }
        }
    }

    private func saveFlights(_ flights: TripFlights?, for person: UUID, baseline: SharedTripPlanning) -> Bool {
        guard let uid = trip.memberIDs.first(where: { SharedTripPlanning.personID($0) == person }),
              isOrganizer || uid == store.userID else { return false }
        let existing = baseline.flights[uid]
        guard isOrganizer || (existing?.ownerID ?? uid) == store.userID else { return false }
        var updated = flights
        updated?.ownerID = existing == nil ? store.userID : existing?.ownerID
        return savePlanning(baseline) { $0.flights[uid] = updated }
    }

    private func savePlanning(_ baseline: SharedTripPlanning, change: (inout SharedTripPlanning) -> Void) -> Bool {
        guard planningLoaded, !savingPlanning, baseline.revision == planning.revision else { return false }
        var updated = baseline
        change(&updated)
        updated.revision += 1
        savingPlanning = true
        Task {
            defer { savingPlanning = false }
            do {
                try await store.savePlanning(updated, tripID: trip.id)
                if updated.revision >= planning.revision { planning = updated }
            } catch {
                AppTelemetry.recordFailure(.saveTripPlans, error: error)
                planningError = true
            }
        }
        return true
    }
}

private struct SharedTripForm: View {
    let store: SharedTripStore
    let isNew: Bool
    var onCreated: (SharedTrip) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: SharedTrip
    @State private var coverEdit: TripCoverEdit?
    @AppStorage(FirstRunTip.Topic.createTrip.storageKey) private var dismissedCreateTip = false
    @State private var saving = false
    @State private var error: String?

    init(store: SharedTripStore, trip: SharedTrip? = nil, onCreated: @escaping (SharedTrip) -> Void = { _ in }) {
        self.store = store
        self.onCreated = onCreated
        isNew = trip == nil
        let today = Calendar.current.startOfDay(for: .now)
        _draft = State(initialValue: trip ?? SharedTrip(
            id: UUID().uuidString, name: "", resort: "", notes: "", startDate: today, endDate: today,
            organizerID: store.userID, memberIDs: [store.userID]
        ))
    }

    private var capacity: Binding<Int> {
        Binding(
            get: { draft.capacity ?? 0 },
            set: { draft.capacity = $0 == 0 ? nil : $0 }
        )
    }

    private var canSave: Bool {
        !saving &&
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !draft.resort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        draft.endDate >= draft.startDate &&
        (!isNew || (draft.capacity ?? 0) > 0)
    }

    var body: some View {
        NavigationStack {
            List {
                if isNew && !dismissedCreateTip {
                    FirstRunTip(.createTrip)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                TripCoverField(trip: draft, store: store, isNew: isNew, edit: $coverEdit)

                TextField("Trip name", text: $draft.name)
                    .peakInputBox()
                ResortField(resort: $draft.resort)
                Section {
                    TripCountStepper(value: capacity, minimum: 0, maximum: TripCountLimit.capacity) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isNew ? "Max People (Required)" : "Max People")
                            Group {
                                if let capacity = draft.capacity {
                                    Text(capacity, format: .number)
                                } else {
                                    Text(isNew ? "Choose a number" : "No limit")
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Include yourself and everyone who can join. The estimate uses this number to split shared costs.")
                }
                TripDateRangeField(start: $draft.startDate, end: $draft.endDate)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .peakInputBox()
                    .keyboardDoneToolbar()
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .peakTripList()
            .navigationTitle(isNew ? Text("Create Trip") : Text("Edit Trip"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Create Trip" : "Save") { Task { await save() } }
                        .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() async {
        guard canSave else { return }
        saving = true
        defer { saving = false }
        var trip = draft
        trip.name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.resort = trip.resort.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if isNew {
                let createdTrip = try await store.create(trip, coverEdit: coverEdit)
                AppTelemetry.tripCreated()
                dismissedCreateTip = true
                onCreated(createdTrip)
            } else {
                try await store.update(trip, coverEdit: coverEdit)
            }
            dismiss()
        } catch {
            if isNew { AppTelemetry.recordFailure(.createTrip, error: error) }
            self.error = error.localizedDescription
        }
    }
}

private struct TripCodeForm: View {
    let store: SharedTripStore
    let trip: SharedTrip?
    let initialCode: String
    let onJoined: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @State private var input: String
    @State private var createdCode: String?
    @State private var copiedCode = false
    @State private var textDraft: InviteTextDraft?
    @State private var choosingTextContact = false
    @State private var deliveryError: LocalizedStringKey?
    @State private var working = false
    @State private var error: String?
    @State private var joinNotice: JoinNotice?

    init(store: SharedTripStore, trip: SharedTrip? = nil, initialCode: String = "",
         onJoined: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.trip = trip
        self.initialCode = initialCode
        self.onJoined = onJoined
        _input = State(initialValue: trip == nil ? initialCode : "")
    }

    private struct JoinNotice {
        let title: LocalizedStringKey
        let message: LocalizedStringKey
        var tripID: String?
    }

    var body: some View {
        NavigationStack {
            List {
                if let trip, let createdCode {
                    Text(createdCode)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                    Button(copiedCode ? "Code Copied" : "Copy Invite Code", systemImage: copiedCode ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = createdCode
                        copiedCode = true
                    }
                    let message = inviteMessage(trip: trip, code: createdCode)
                    Button("Email Invite", systemImage: "envelope") {
                        emailInvite(message, tripName: trip.name)
                    }
                    Button("Text Invite", systemImage: "message") {
                        guard InviteMessageComposer.canSendText else {
                            deliveryError = "Text messaging is unavailable on this device. You can still copy or share the invite code."
                            return
                        }
                        choosingTextContact = true
                    }
                    ShareLink(item: message) {
                        Label("Share Invite Code", systemImage: "square.and.arrow.up")
                    }
                } else {
                    if trip == nil {
                        TextField("Invite Code", text: $input)
                            .peakInputBox()
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        TextField("Google account email", text: $input)
                            .peakInputBox()
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("They’ll need to sign in with this Google account. The invite expires in six days.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if trip == nil {
                        SkiJoinSlider(isJoining: working) {
                            Task { await submit() }
                        }
                        .disabled(cannotSubmit)
                    } else {
                        Button("Create Invite Code") {
                            Task { await submit() }
                        }
                        .disabled(cannotSubmit)
                    }
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .peakTripList()
            .navigationTitle(trip == nil
                ? Text(initialCode.isEmpty ? "Join With a Code" : "Join Trip")
                : Text("Invite by Email"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(working)
                }
            }
            .inviteContactPicker(isPresented: $choosingTextContact) { number in
                guard let trip, let createdCode else { return }
                textDraft = InviteTextDraft(code: createdCode, message: inviteMessage(trip: trip, code: createdCode), recipient: number)
            }
            .sheet(item: $textDraft) { draft in
                InviteMessageComposer(message: draft.message, recipient: draft.recipient)
                    .ignoresSafeArea()
            }
            .alert("Couldn’t Open Invite", isPresented: Binding(
                get: { deliveryError != nil },
                set: { if !$0 { deliveryError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                if let deliveryError { Text(deliveryError) }
            }
            .alert(joinNotice?.title ?? "Join Trip", isPresented: Binding(
                get: { joinNotice != nil },
                set: { if !$0 { joinNotice = nil } }
            ), presenting: joinNotice) { notice in
                if let tripID = notice.tripID {
                    Button("OK") {
                        onJoined(tripID)
                        dismiss()
                    }
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: { notice in
                Text(notice.message)
            }
            .interactiveDismissDisabled(working)
        }
    }

    private var cannotSubmit: Bool {
        working || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func inviteMessage(trip: SharedTrip, code: String) -> String {
        tripInviteMessage(name: trip.name, code: code, locale: locale)
    }

    private func emailInvite(_ message: String, tripName: String) {
        var email = URLComponents()
        email.scheme = "mailto"
        email.path = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        email.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: LocalizedStringResource("Peak Plans invite: \(tripName)", locale: locale))),
            URLQueryItem(name: "body", value: message),
        ]
        // Escape literal plus signs in the subject and body for mail clients that decode them as spaces.
        email.percentEncodedQuery = email.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = email.url else {
            deliveryError = "Couldn’t open an email draft. You can still copy or share the invite code."
            return
        }
        openURL(url) { accepted in
            if !accepted {
                deliveryError = "Couldn’t open an email draft. You can still copy or share the invite code."
            }
        }
    }

    private func submit() async {
        guard !cannotSubmit else { return }
        working = true
        error = nil
        defer { working = false }
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        do {
            if let trip {
                guard value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
                    error = String(localized: LocalizedStringResource("Enter the email address they use to sign in with Google.", locale: locale))
                    return
                }
                createdCode = try await store.invite(email: value, tripID: trip.id)
            } else {
                let result = try await store.join(code: value)
                AppTelemetry.inviteJoined(alreadyJoined: result.alreadyJoined)
                joinNotice = JoinNotice(
                    title: result.alreadyJoined ? "Already in this trip" : "You joined the trip",
                    message: result.alreadyJoined
                        ? "This trip is already on your trip list."
                        : "You can find it in your trip list.",
                    tripID: result.tripID
                )
            }
        } catch let error as TripJoinError {
            AppTelemetry.inviteJoinFailed(error)
            joinNotice = switch error {
            case .invalidCode:
                JoinNotice(title: "Invalid invite code", message: "Paste the invite code from the invitation.")
            case .expired:
                JoinNotice(title: "Invite expired", message: "Ask the organizer for a new invite.")
            case .full:
                JoinNotice(title: "Trip is full", message: "Ask the host if they can raise the limit.")
            case .unavailableTextInvite:
                JoinNotice(title: "Invite unavailable", message: "This text invite has expired, was used, or the trip was deleted. Ask the organizer for a new invite.")
            case .unavailableEmailInvite:
                JoinNotice(title: "Check your Google account", message: "Use the Google account the organizer invited. If this is the right account, ask for a new invite.")
            }
        } catch {
            if trip == nil {
                AppTelemetry.inviteJoinFailed(error)
                joinNotice = JoinNotice(title: "Couldn’t Join Trip", message: "Check your connection and try again.")
            } else {
                self.error = error.localizedDescription
            }
        }
    }
}


private func tripInviteMessage(name: String, code: String, locale: Locale) -> String {
    guard let link = TripInviteLink.url(for: code) else { return code }
    return String(localized: LocalizedStringResource(
        "Join \(name) in Peak Plans:\n\(link.absoluteString)\n\nInvite code: \(code)",
        locale: locale
    ))
}

struct TripInviteJoinView: View {
    @EnvironmentObject private var account: GoogleAccount
    @Environment(\.dismiss) private var dismiss
    let invite: TripInviteLink
    let onJoined: (String) -> Void

    var body: some View {
        if let store = account.sharedTripStore {
            TripCodeForm(store: store, initialCode: invite.code, onJoined: onJoined)
        } else {
            NavigationStack {
                List {
                    Text("Sign in with Google to accept this trip invite.")
                    Button("Sign in with Google") {
                        Task { await account.signIn() }
                    }
                    .disabled(!account.isConfigured || account.isSigningIn)
                }
                .peakTripList()
                .navigationTitle("Join Trip")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
                .alert("Couldn’t Complete Google Sign-In", isPresented: $account.showError) {
                    Button("OK", role: .cancel) {}
                }
            }
        }
    }
}

private struct InviteTextDraft: Identifiable {
    let code: String
    let message: String
    let recipient: String?

    var id: String { code }
}

struct SharedRSVPMenu: View {
    let status: SharedRSVP
    var showsChevron = false
    let onSelect: (SharedRSVP) -> Void

    var body: some View {
        Menu {
            ForEach(SharedRSVP.choices, id: \.self) { choice in
                Button(role: choice == .declined ? .destructive : nil) {
                    onSelect(choice)
                } label: {
                    if choice == status {
                        Label(LocalizedStringKey(choice.title), systemImage: "checkmark")
                    } else {
                        Text(LocalizedStringKey(choice.title))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(LocalizedStringKey(status.title))
                if showsChevron {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityHint("Change RSVP")
    }
}

struct HomeTripAvatars: View {
    let tripID: String
    let store: SharedTripStore

    @State private var members: [SharedTripMember] = []
    @State private var listener: ListenerRegistration?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(members.prefix(4)) { member in
                SharedMemberAvatar(member: member, store: store, size: 26)
            }
            if members.count > 4 {
                Text("+\(members.count - 4)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            listener?.remove()
            listener = store.watchMembers(tripID: tripID) { result in
                Task { @MainActor in
                    if case .success(let people) = result { members = people }
                }
            }
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }
}

private struct SharedMemberAvatar: View {
    let member: SharedTripMember
    let store: SharedTripStore
    let size: CGFloat
    @AppStorage("profilePhoto") private var profilePhoto = Data()
    @AppStorage("profilePhotoOwner") private var profilePhotoOwner = ""

    var body: some View {
        let isCurrentUser = member.id == store.userID
        let canUseLocalPhoto = isCurrentUser && (profilePhotoOwner.isEmpty || profilePhotoOwner == store.userID)
        ProfileAvatar(
            photoData: canUseLocalPhoto && !profilePhoto.isEmpty ? profilePhoto : (member.photoThumbnail ?? Data()),
            size: size,
            name: isCurrentUser ? store.displayName : member.name
        )
    }
}

struct HomeTripRSVP: View {
    let trip: SharedTrip
    let store: SharedTripStore
    let showsReminder: Bool

    @AppStorage private var reminderDismissed: Bool
    @State private var status: SharedRSVP?
    @State private var loadFailed = false
    @State private var listener: ListenerRegistration?
    @State private var confirmingLeave = false
    @State private var isSaving = false
    @State private var saveError = false
    @State private var leaveError = false

    init(trip: SharedTrip, store: SharedTripStore, showsReminder: Bool) {
        self.trip = trip
        self.store = store
        self.showsReminder = showsReminder
        _reminderDismissed = AppStorage(wrappedValue: false, "rsvpReminder.\(trip.id).\(store.userID)")
    }

    var body: some View {
        LabeledContent {
            if let status {
                SharedRSVPMenu(status: status, showsChevron: true) { choice in
                    if choice == .declined {
                        confirmingLeave = true
                    } else if choice != status {
                        Task { await update(choice) }
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isSaving)
            } else if loadFailed {
                Button("Try Again", action: watchStatus)
                    .buttonStyle(.borderless)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        } label: {
            if showsReminder && status == .invited && !reminderDismissed {
                HStack(spacing: 4) {
                    Text("RSVP requested")
                        .fontWeight(.medium)
                        .foregroundStyle(PeakTheme.action)
                    Button {
                        reminderDismissed = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Dismiss RSVP reminder")
                }
            } else {
                Text("RSVP")
            }
        }
        .font(.subheadline)
        .padding(.top, 4)
        .onAppear(perform: watchStatus)
        .onDisappear {
            listener?.remove()
            listener = nil
        }
        .confirmLeaveTrip(isPresented: $confirmingLeave) { Task { await update(.declined) } }
        .alert("Couldn’t Save RSVP", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        }
        .alert("Couldn’t Leave Trip", isPresented: $leaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func watchStatus() {
        listener?.remove()
        loadFailed = false
        listener = store.watchMyRSVP(tripID: trip.id) { result in
            switch result {
            case .success(let status):
                self.status = status
                loadFailed = status == nil
            case .failure:
                loadFailed = true
            }
        }
    }

    private func update(_ choice: SharedRSVP) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            if choice == .declined {
                try await store.leave(tripID: trip.id)
            } else {
                try await store.setRSVP(choice, tripID: trip.id, memberID: store.userID)
            }
        } catch {
            if choice == .declined { leaveError = true } else { saveError = true }
        }
    }
}

private extension View {
    func confirmLeaveTrip(isPresented: Binding<Bool>, onConfirm: @escaping () -> Void) -> some View {
        alert("Leave Trip?", isPresented: isPresented) {
            Button("Leave Trip", role: .destructive, action: onConfirm)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your travel entries, gear offers, and reservations will be removed from this trip.")
        }
    }
}
