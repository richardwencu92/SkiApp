import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

struct SharedTripsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var account: GoogleAccount

    var body: some View {
        NavigationStack {
            Group {
                if let user = account.user {
                    let name = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    SharedTripList(store: SharedTripStore(
                        userID: user.uid,
                        displayName: name.isEmpty ? "Participant" : String(name.prefix(120))
                    ))
                    .id(user.uid)
                } else {
                    ContentUnavailableView {
                        Label("Shared Trips", systemImage: "person.2")
                    } description: {
                        Text("Sign in with Google to create or join a shared trip.")
                    } actions: {
                        Button("Sign in with Google") {
                            Task { await account.signIn() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!account.isConfigured || account.isSigningIn)
                    }
                }
            }
            .navigationTitle("Shared Trips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Couldn’t Complete Google Sign-In", isPresented: $account.showError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

private struct SharedTripList: View {
    let store: SharedTripStore
    @StateObject private var feed = SharedTripFeed()
    @State private var isCreating = false
    @State private var isJoining = false

    var body: some View {
        List {
            Section {
                Button("Create Shared Trip", systemImage: "plus") { isCreating = true }
                Button("Join With a Code", systemImage: "person.badge.plus") { isJoining = true }
            }

            if let error = feed.error {
                Text(error).foregroundStyle(.secondary)
                Button("Try Again") { feed.start(store) }
            } else if feed.loading {
                ProgressView()
            } else if feed.trips.isEmpty {
                Text("No shared trips yet.").foregroundStyle(.secondary)
            }

            ForEach(feed.trips) { trip in
                NavigationLink(value: trip.id) {
                    VStack(alignment: .leading) {
                        Text(trip.name).font(.headline)
                        Text(trip.resort).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationDestination(for: String.self) { id in
            if let trip = feed.trips.first(where: { $0.id == id }) {
                SharedTripDetail(trip: trip, store: store)
            }
        }
        .sheet(isPresented: $isCreating) {
            SharedTripForm(store: store)
        }
        .sheet(isPresented: $isJoining) {
            TripCodeForm(store: store)
        }
        .onAppear { feed.start(store) }
    }
}

@MainActor
private final class SharedTripFeed: ObservableObject {
    @Published private(set) var trips: [SharedTrip] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = true

    private var listener: ListenerRegistration?

    func start(_ store: SharedTripStore) {
        listener?.remove()
        loading = true
        error = nil
        listener = store.watchTrips { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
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

private struct SharedTripDetail: View {
    let trip: SharedTrip
    let store: SharedTripStore

    @State private var members: [SharedTripMember] = []
    @State private var listener: ListenerRegistration?
    @State private var error: String?
    @State private var isEditing = false
    @State private var isInviting = false

    private var isOrganizer: Bool { store.userID == trip.organizerID }

    var body: some View {
        List {
            Section("Trip Details") {
                Label(trip.resort, systemImage: "mountain.2")
                LabeledContent("Start") { Text(trip.startDate, format: .dateTime.month().day().year()) }
                LabeledContent("End") { Text(trip.endDate, format: .dateTime.month().day().year()) }
                if !trip.notes.isEmpty { Text(trip.notes) }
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
                        Text(member.name)
                    }
                }

                if isOrganizer {
                    Button("Invite by Google Email", systemImage: "person.badge.plus") { isInviting = true }
                }
            }

            if let error {
                Text(error).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(trip.name)
        .toolbar {
            if isOrganizer {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) { SharedTripForm(store: store, trip: trip) }
        .sheet(isPresented: $isInviting) { TripCodeForm(store: store, trip: trip) }
        .onAppear {
            listener?.remove()
            listener = store.watchMembers(tripID: trip.id) { result in
                Task { @MainActor in
                    switch result {
                    case .success(let members): self.members = members
                    case .failure(let error): self.error = error.localizedDescription
                    }
                }
            }
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }
}

private struct SharedTripForm: View {
    let store: SharedTripStore
    let isNew: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var draft: SharedTrip
    @State private var saving = false
    @State private var error: String?

    init(store: SharedTripStore, trip: SharedTrip? = nil) {
        self.store = store
        isNew = trip == nil
        let today = Calendar.current.startOfDay(for: .now)
        _draft = State(initialValue: trip ?? SharedTrip(
            id: UUID().uuidString, name: "", resort: "", notes: "", startDate: today, endDate: today,
            organizerID: store.userID, memberIDs: [store.userID]
        ))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Trip name", text: $draft.name)
                TextField("Ski resort", text: $draft.resort)
                DatePicker("Start", selection: $draft.startDate, displayedComponents: .date)
                DatePicker("End", selection: $draft.endDate, in: draft.startDate..., displayedComponents: .date)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .navigationTitle(isNew ? Text("Create Shared Trip") : Text("Edit Trip"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.startDate) { draft.endDate = max(draft.startDate, draft.endDate) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(saving || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  draft.resort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
            if isNew { try await store.create(trip) }
            else { try await store.update(trip) }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct TripCodeForm: View {
    let store: SharedTripStore
    var trip: SharedTrip?

    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var createdCode: String?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let trip, let createdCode {
                    Text(createdCode)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                    ShareLink(item: "Join \(trip.name) in SkiApp. Open Shared Trips, choose Join With a Code, and paste this code:\n\(createdCode)") {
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
            .navigationTitle(trip == nil ? Text("Join With a Code") : Text("Invite by Google Email"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(working)
                }
            }
            .interactiveDismissDisabled(working)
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
                    error = String(localized: "Enter a valid Google email address.")
                    return
                }
                createdCode = try await store.invite(email: value, tripID: trip.id)
            } else {
                try await store.join(code: value)
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
