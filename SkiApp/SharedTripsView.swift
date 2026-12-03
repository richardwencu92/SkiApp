import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI
import UIKit

struct TripActionsView: View {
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
                Button("Create Trip", systemImage: "plus") { action = .create }
            }
            .sheet(item: $action, onDismiss: {
                if completed { dismiss() }
            }) { action in
                if let store = account.sharedTripStore {
                    switch action {
                    case .join:
                        TripCodeForm(store: store, onJoined: { completed = true })
                    case .create:
                        SharedTripForm(store: store, onCreated: { _ in completed = true })
                    }
                } else {
                    signInPrompt(for: action)
                }
            }
            .peakPageBackground()
            .navigationTitle("Ski Trips")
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
                .buttonStyle(.borderedProminent)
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
        let name = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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
    @State private var textInvite: InviteTextDraft?
    @State private var textInviteError = false

    @State private var members: [SharedTripMember] = []
    @State private var listener: ListenerRegistration?
    @State private var error: String?
    @State private var isEditing = false
    @State private var isInviting = false
    @State private var selectedSection: TripSection = .event
    @State private var planning = SharedTripPlanning()
    @State private var planningListener: ListenerRegistration?
    @State private var planningLoaded = false
    @State private var planningLoadFailed = false
    @State private var savingPlanning = false
    @State private var planningError = false
    @AppStorage("profileSkiingLevel") private var skiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var snowboardingLevel: String?

    private var isOrganizer: Bool { store.userID == trip.organizerID }

    var body: some View {
        Group {
            if selectedSection == .event {
                eventPage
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
            TripSectionSelector(selectedSection: $selectedSection)
        }
        .sheet(isPresented: $isEditing) { SharedTripForm(store: store, trip: trip) }
        .sheet(isPresented: $isInviting) { TripCodeForm(store: store, trip: trip) }
        .sheet(item: $textInvite) { invite in
            if InviteMessageComposer.canSendText {
                InviteMessageComposer(message: invite.message)
                    .ignoresSafeArea()
            } else {
                NavigationStack {
                    Form {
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
                    .peakPageBackground()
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
        .alert("Couldn’t Save Trip Plans", isPresented: $planningError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again. If someone else edited the trip, use the latest details.")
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
        let data = current.tripViewData(trip, members: members, userID: store.userID)
        let access = SharedPlanningAccess(
            isOrganizer: isOrganizer,
            ownedRentalIDs: Set((current.cars[store.userID] ?? []).map(\.id)),
            lockedRentalDrivers: current.lockedRentalDrivers(organizerID: trip.organizerID, members: members),
            displayName: store.displayName
        )
        return Group {
            switch selectedSection {
            case .event:
                EmptyView()
            case .travel:
                TripTravelView(trip: data, onDelete: { person in
                    saveFlights(nil, for: person, baseline: current)
                }) { person, flights in
                    saveFlights(flights, for: person, baseline: current)
                }
            case .rentalCar:
                TripRentalCarView(trip: data) { rentals in
                    var updated = current
                    updated.reviseCars(rentals, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                    let existingCount = current.cars[store.userID]?.count ?? 0
                    let newCount = updated.cars[store.userID]?.count ?? 0
                    guard newCount <= max(1, existingCount) else { return false }
                    return savePlanning(current) { $0 = updated }
                }
            case .lodging:
                TripLodgingView(trip: data) { lodging in
                    savePlanning(current) {
                        $0.reviseLodging(lodging, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                    }
                }
            case .gear:
                TripGearView(trip: data, checklistKey: "\(trip.id).\(store.userID)") { offers in
                    savePlanning(current) {
                        $0.reviseGear(offers, userID: store.userID, memberIDs: trip.memberIDs, isOrganizer: isOrganizer)
                    }
                }
            }
        }
        .environment(\.sharedPlanningAccess, access)
    }

    private var eventPage: some View {
        List {
            Section {
                TripCoverView(resort: trip.resort, isBreckenridge: trip.preview.isBreckenridge)
            }

            Section("Trip Details") {
                Label(trip.resort, systemImage: "mountain.2")
                LabeledContent("Start") { Text(trip.startDate, format: .dateTime.month().day().year()) }
                LabeledContent("End") { Text(trip.endDate, format: .dateTime.month().day().year()) }
                LabeledContent("Trip Capacity") {
                    if let capacity = trip.capacity {
                        Text(capacity, format: .number)
                    } else {
                        Text("No limit set")
                    }
                }
                if !trip.notes.isEmpty { Text(trip.notes) }
            }

            BreckenridgeSnowView(isSupported: trip.preview.isBreckenridge)
                .id(trip.preview.isBreckenridge)

            if planningLoaded {
                TripCostSummary(
                    costs: [planning.lodging?.costCents] + planning.rentals.map(\.costCents),
                    participantCount: max(1, trip.memberIDs.count)
                )
                .environment(\.sharedPlanningAccess, SharedPlanningAccess(
                    isOrganizer: isOrganizer, ownedRentalIDs: [], displayName: store.displayName
                ))
            }

            Section("Participants") {
                ForEach(members) { member in
                    LabeledContent {
                        if member.id != trip.organizerID && (isOrganizer || member.id == store.userID) {
                            Menu {
                                ForEach([SharedRSVP.going, .declined], id: \.self) { status in
                                    Button {
                                        Task {
                                            do { try await store.setRSVP(status, tripID: trip.id, memberID: member.id) }
                                            catch { self.error = error.localizedDescription }
                                        }
                                    } label: {
                                        Text(LocalizedStringKey(status.title))
                                    }
                                }
                            } label: {
                                Text(LocalizedStringKey(member.status.title))
                            }
                        } else {
                            Text(LocalizedStringKey(member.id == trip.organizerID ? "Organizer" : member.status.title))
                        }
                    } label: {
                        ParticipantSportBadge(
                            name: member.name,
                            skiing: SkiLevel(rawValue: member.skiingLevel ?? ""),
                            snowboarding: SkiLevel(rawValue: member.snowboardingLevel ?? ""),
                            legacyLevel: nil,
                            allowsEditing: member.id == store.userID
                        ) { ProfileSettingsView() }
                    }
                }

                if isOrganizer {
                    Button("Invite by Google Email", systemImage: "envelope") { isInviting = true }
                        .disabled(creatingTextInvite)
                    Button("Invite by Text", systemImage: "message") {
                        Task { await createTextInvite() }
                    }
                    .disabled(creatingTextInvite)
                }
            }

            if let error {
                Text(error).foregroundStyle(.secondary)
            }
        }
        .peakPageBackground()
    }

    private func createTextInvite() async {
        guard isOrganizer, !creatingTextInvite else { return }
        creatingTextInvite = true
        defer { creatingTextInvite = false }
        do {
            let code = try await store.textInvite(tripID: trip.id)
            textInvite = InviteTextDraft(
                code: code,
                message: String(localized: LocalizedStringResource(
                    "Join \(trip.name) in Peak Plans. Tap + on Ski Trips, choose Join Trip, and paste this one-time code:\n\(code)",
                    locale: locale
                ))
            )
        } catch {
            textInviteError = true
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
        return savePlanning(baseline) { $0.flights[uid] = flights }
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

    var body: some View {
        NavigationStack {
            Form {
                TextField("Trip name", text: $draft.name)
                ResortField(resort: $draft.resort)
                Stepper(value: capacity, in: 0...Int.max) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Trip Capacity")
                        Group {
                            if let capacity = draft.capacity {
                                Text(capacity, format: .number)
                            } else {
                                Text("No limit set")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                TripDateRangeField(start: $draft.startDate, end: $draft.endDate)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .peakPageBackground()
            .navigationTitle(isNew ? Text("Create Shared Trip") : Text("Edit Trip"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(saving || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  draft.resort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  draft.endDate < draft.startDate)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var trip = draft
        trip.name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.resort = trip.resort.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if isNew {
                try await store.create(trip)
                onCreated(trip)
            } else {
                try await store.update(trip)
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct TripCodeForm: View {
    let store: SharedTripStore
    var trip: SharedTrip?
    var onJoined: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @State private var input = ""
    @State private var createdCode: String?
    @State private var copiedCode = false
    @State private var textDraft: InviteTextDraft?
    @State private var deliveryError: LocalizedStringKey?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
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
                        textDraft = InviteTextDraft(code: createdCode, message: message)
                    }
                    ShareLink(item: message) {
                        Label("Share Invite Code", systemImage: "square.and.arrow.up")
                    }
                } else {
                    if trip == nil {
                        TextField("Invite Code", text: $input)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        TextField("Google Email", text: $input)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("The code only works for this Google account and expires after six days.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button(trip == nil ? "Join Trip" : "Create Invite Code") {
                        Task { await submit() }
                    }
                    .disabled(working || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .peakPageBackground()
            .navigationTitle(trip == nil ? Text("Join With a Code") : Text("Invite by Google Email"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(working)
                }
            }
            .sheet(item: $textDraft) { draft in
                InviteMessageComposer(message: draft.message)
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
            .interactiveDismissDisabled(working)
        }
    }

    private func inviteMessage(trip: SharedTrip, code: String) -> String {
        String(localized: LocalizedStringResource(
            "Join \(trip.name) in Peak Plans. Tap + on Ski Trips, choose Join Trip, and paste this code:\n\(code)",
            locale: locale
        ))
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
        working = true
        error = nil
        defer { working = false }
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        do {
            if let trip {
                guard value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
                    error = String(localized: LocalizedStringResource("Enter a valid Google email address.", locale: locale))
                    return
                }
                createdCode = try await store.invite(email: value, tripID: trip.id)
            } else {
                try await store.join(code: value)
                onJoined()
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}


private struct InviteTextDraft: Identifiable {
    let code: String
    let message: String

    var id: String { code }
}
