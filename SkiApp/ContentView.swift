import SwiftUI

struct ContentView: View {
    @Environment(\.locale) private var locale
    @AppStorage("skiTrips") private var savedTrips = Data()
    @State private var isCreatingTrip = false
    @State private var isShowingCalendar = false
    @State private var isShowingSharedTrips = false
    @State private var tripPath: [SkiTrip.ID] = []
    @State private var didChooseLaunchTrip = false

    private var trips: [SkiTrip] {
        let decoded = (try? JSONDecoder().decode([SkiTrip].self, from: savedTrips)) ?? []
        return decoded.sorted { $0.startDate < $1.startDate }
    }

    var body: some View {
        let sortedTrips = trips
        return NavigationStack(path: $tripPath) {
            List {
                if sortedTrips.isEmpty {
                    ContentUnavailableView {
                        Label("No ski trips yet", systemImage: "mountain.2")
                    } description: {
                        Text("Pick a resort and dates, then invite your group.")
                    } actions: {
                        Button("Create a Trip", systemImage: "plus") {
                            isCreatingTrip = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                }

                ForEach(sortedTrips) { trip in
                    let expanded = trip.id == sortedTrips.first?.id
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            if expanded {
                                TripCoverView(trip: trip, height: 145)
                                    .buttonStyle(.borderless)
                            }
                            NavigationLink(value: trip.id) {
                                tripPreview(trip, expanded: expanded)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationDestination(for: SkiTrip.ID.self) { tripID in
                if let trip = sortedTrips.first(where: { $0.id == tripID }) {
                    TripDetailView(trip: trip, onSaveTrip: updateTrip)
                }
            }
            .navigationTitle("Ski Trips")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Create a Trip", systemImage: "plus") {
                        isCreatingTrip = true
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Shared Trips", systemImage: "person.2") {
                        isShowingSharedTrips = true
                    }
                    .labelStyle(.iconOnly)
                    Button("Trip Calendar", systemImage: "calendar") {
                        isShowingCalendar = true
                    }
                    .labelStyle(.iconOnly)
                    ProfileButton()
                }
            }
            .sheet(isPresented: $isCreatingTrip) {
                TripFormView(onSave: addTrip)
            }
            .sheet(isPresented: $isShowingSharedTrips) {
                SharedTripsView()
            }
            .sheet(isPresented: $isShowingCalendar) {
                TripCalendarView(trips: sortedTrips) { tripID in
                    isShowingCalendar = false
                    tripPath.append(tripID)
                }
            }
        }
        .task {
            guard !didChooseLaunchTrip else { return }
            didChooseLaunchTrip = true
            let today = Calendar.current.startOfDay(for: .now)
            if tripPath.isEmpty, let nextTrip = sortedTrips.first(where: { $0.endDate >= today }) {
                tripPath = [nextTrip.id]
            }
        }
    }

    private func tripPreview(_ trip: SkiTrip, expanded: Bool) -> some View {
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
                        Text("\(trip.goingCount) going")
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

    private func addTrip(_ trip: SkiTrip) -> Bool {
        do {
            let existing = savedTrips.isEmpty ? [] : try JSONDecoder().decode([SkiTrip].self, from: savedTrips)
            savedTrips = try JSONEncoder().encode(existing + [trip])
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
                    TextField("Ski resort", text: $draft.resort)
                }

                if !isEditing {
                    Section("Dates") {
                        DatePicker("Start", selection: $draft.startDate, displayedComponents: .date)
                        DatePicker("End", selection: $draft.endDate, in: draft.startDate..., displayedComponents: .date)
                    }
                }

                Section("Notes") {
                    TextField("Meeting spot, lodging, or other details", text: $draft.notes, axis: .vertical)
                }
            }
            .navigationTitle(Text(isEditing ? "Edit Trip" : "New Ski Trip"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.startDate) {
                draft.endDate = max(draft.startDate, draft.endDate)
            }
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
