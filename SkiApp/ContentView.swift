import SwiftUI

struct ContentView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var account: GoogleAccount
    @StateObject private var sharedFeed = SharedTripFeed()
    @AppStorage("skiTrips") private var savedTrips = Data()
    @State private var isCreatingTrip = false
    @State private var isShowingCalendar = false
    @State private var tripPath: [SkiTrip.ID] = []
    @State private var didChooseLaunchTrip = false

    private var trips: [SkiTrip] {
        let decoded = (try? JSONDecoder().decode([SkiTrip].self, from: savedTrips)) ?? []
        return decoded.sorted { $0.startDate < $1.startDate }
    }

    var body: some View {
        let sharedTrips = sharedFeed.trips
        let sortedTrips = (trips + sharedTrips.map(\.preview)).sorted { $0.startDate < $1.startDate }
        return NavigationStack(path: $tripPath) {
            List {
                if let error = sharedFeed.error {
                    Section {
                        Text(error).foregroundStyle(.secondary)
                        Button("Try Again") { sharedFeed.start(account.sharedTripStore) }
                    }
                }

                if sortedTrips.isEmpty && sharedFeed.loading && account.sharedTripStore != nil {
                    ProgressView()
                } else if sortedTrips.isEmpty {
                    ContentUnavailableView {
                        Label("No ski trips yet", systemImage: "mountain.2")
                    } description: {
                        Text("Pick a resort and dates, then invite your group.")
                    }
                    .listRowBackground(Color.clear)
                }

                ForEach(sortedTrips) { trip in
                    let expanded = trip.id == sortedTrips.first?.id
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            if expanded {
                                TripCoverView(resort: trip.resort, height: 145, isBreckenridge: trip.isBreckenridge)
                                    .buttonStyle(.borderless)
                            }
                            NavigationLink(value: trip.id) {
                                tripPreview(trip, expanded: expanded, sharedMemberCount: sharedTrips.first { $0.previewID == trip.id }?.memberIDs.count)
                            }
                        }
                        .listRowBackground(expanded ? PeakTheme.highlight : Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .peakPageBackground()
            .navigationDestination(for: SkiTrip.ID.self) { tripID in
                if let trip = sharedTrips.first(where: { $0.previewID == tripID }),
                   let store = account.sharedTripStore {
                    SharedTripDetail(trip: trip, store: store)
                } else if let trip = trips.first(where: { $0.id == tripID }) {
                    TripDetailView(trip: trip, onSaveTrip: updateTrip, onDeleteTrip: deleteTrip)
                }
            }
            .navigationTitle("Ski Trips")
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
            .sheet(isPresented: $isCreatingTrip) {
                TripActionsView()
            }
            .sheet(isPresented: $isShowingCalendar) {
                TripCalendarView(trips: sortedTrips) { tripID in
                    isShowingCalendar = false
                    tripPath.append(tripID)
                }
            }
        }
        .task(id: account.sharedTripStore?.userID) {
            tripPath.removeAll { path in sharedFeed.trips.contains { $0.previewID == path } }
            sharedFeed.start(account.sharedTripStore)
            if account.sharedTripStore == nil && !trips.isEmpty {
                chooseLaunchTrip(from: trips)
            }
        }
        .onChange(of: sharedFeed.loading) {
            if !sharedFeed.loading, account.sharedTripStore != nil {
                chooseLaunchTrip(from: sortedTrips)
            }
        }
    }

    private func chooseLaunchTrip(from trips: [SkiTrip]) {
        guard !didChooseLaunchTrip else { return }
        didChooseLaunchTrip = true
        let today = Calendar.current.startOfDay(for: .now)
        if tripPath.isEmpty, !isCreatingTrip, let nextTrip = trips.first(where: { $0.endDate >= today }) {
            tripPath = [nextTrip.id]
        }
    }

    private func tripPreview(_ trip: SkiTrip, expanded: Bool, sharedMemberCount: Int?) -> some View {
        VStack(alignment: .leading, spacing: expanded ? 8 : 5) {
            Text(trip.name)
                .font(expanded ? .title3.weight(.semibold) : .headline)
            Text(trip.resort)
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
            tripPath.removeAll { $0 == tripID }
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
