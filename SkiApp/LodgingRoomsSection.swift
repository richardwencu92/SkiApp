import SwiftUI

enum LodgingRoomEditor: Hashable {
    case add
    case edit(UUID)
}

struct LodgingRoomsSection: View {
    let trip: SkiTrip
    let rooms: [TripRoom]
    let onEdit: (LodgingRoomEditor) -> Void
    let onSave: ([TripRoom]) -> Bool

    @Environment(\.sharedPlanningAccess) private var access
    @Environment(\.locale) private var locale
    @State private var roomToRemove: TripRoom?
    @State private var showSaveError = false

    private var canManageRooms: Bool { access?.isOrganizer != false || access?.ownsLodging == true }

    var body: some View {
        Section {
            if rooms.isEmpty {
                Text("No rooms added yet.")
                    .foregroundStyle(.secondary)
            }

            ForEach(rooms) { room in
                roomRow(room)
            }

            if canManageRooms {
                Button("Add Room", systemImage: "plus.circle") {
                    onEdit(.add)
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("Rooms")
        } footer: {
            if access == nil {
                Text("Each participant can join one room. Assignments are saved on this device.")
            } else {
                Text("Each participant can join one room.")
            }
        }
        .confirmationDialog("Remove Room?", isPresented: Binding(
            get: { roomToRemove != nil },
            set: { if !$0 { roomToRemove = nil } }
        ), titleVisibility: .visible, presenting: roomToRemove) { room in
            Button("Remove Room", role: .destructive) {
                guard canManageRooms, rooms.contains(where: { $0.id == room.id }) else { return }
                showSaveError = !onSave(rooms.filter { $0.id != room.id })
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Anyone in this room will need to choose another room.")
        }
        .alert("Couldn’t Update Room Assignment", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func bedSummary(_ counts: TripRoom.BedCounts) -> String {
        let beds: [(count: Int, label: LocalizedStringResource)] = [
            (counts.king, LocalizedStringResource("\(counts.king) King", locale: locale)),
            (counts.queen, LocalizedStringResource("\(counts.queen) Queen", locale: locale)),
            (counts.full, LocalizedStringResource("\(counts.full) Full", locale: locale)),
        ]
        return beds.filter { $0.count > 0 }
            .map { String(localized: $0.label) }
            .formatted(.list(type: .and).locale(locale))
    }

    private func roomRow(_ room: TripRoom) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(room.name, systemImage: "bed.double")
                    .font(PeakTheme.display(.headline))
                if canManageRooms {
                    Spacer()
                    Menu {
                        Button("Edit Room", systemImage: "pencil") {
                            onEdit(.edit(room.id))
                        }
                        Button("Remove Room", systemImage: "trash", role: .destructive) {
                            roomToRemove = room
                        }
                    } label: {
                        Label("Manage Room", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                }
            }
            Group {
                if let counts = room.bedCounts {
                    Text(verbatim: bedSummary(counts))
                } else {
                    Text("Beds: \(room.beds)")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            TripSeatControls(
                trip: trip,
                members: room.occupants,
                assigned: Set(rooms.flatMap(\.occupants)),
                capacity: room.sleepingSpots,
                joinTitle: "Join Room",
                assignTitle: "Assign Guest",
                leaveTitle: "Leave Room"
            ) { members in
                var updated = rooms
                guard let index = updated.firstIndex(where: { $0.id == room.id }) else { return }
                updated[index].occupants = members
                showSaveError = !onSave(updated)
            }
        }
        .padding(.vertical, 4)
    }
}

struct LodgingRoomForm: View {
    let room: TripRoom?
    let onSave: (String, TripRoom.BedCounts?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var beds: TripRoom.BedCounts
    @State private var initialBeds: TripRoom.BedCounts
    @State private var showSaveError = false

    init(room: TripRoom? = nil, onSave: @escaping (String, TripRoom.BedCounts?) -> Bool) {
        self.room = room
        self.onSave = onSave
        let counts = room?.bedCounts ?? .init(full: room?.beds ?? 0)
        _name = State(initialValue: room?.name ?? "")
        _beds = State(initialValue: counts)
        _initialBeds = State(initialValue: counts)
    }

    private var roomName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changedBeds: TripRoom.BedCounts? { room == nil || beds != initialBeds ? beds : nil }
    private var hasEnoughSpots: Bool { changedBeds.map { $0.sleepingSpots >= (room?.occupants.count ?? 0) } ?? true }

    var body: some View {
        NavigationStack {
            List {
                TextField("Room name", text: $name)
                    .peakInputBox()
                Section("Beds") {
                    bedStepper("Full", count: $beds.full)
                    bedStepper("Queen", count: $beds.queen)
                    bedStepper("King", count: $beds.king)
                    LabeledContent("Room Spots") {
                        Text(beds.sleepingSpots, format: .number)
                    }
                    if !hasEnoughSpots {
                        Text("Keep enough spots for everyone assigned to this room.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .peakTripList()
            .navigationTitle(room == nil ? "Add Room" : "Edit Room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if onSave(roomName, changedBeds) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(roomName.isEmpty || beds.total == 0 || !hasEnoughSpots)
                }
            }
            .alert("Couldn’t Save Room", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func bedStepper(_ title: LocalizedStringKey, count: Binding<Int>) -> some View {
        TripCountStepper(
            value: count,
            minimum: 0,
            maximum: count.wrappedValue + max(initialBeds.total, TripCountLimit.bedsPerRoom) - beds.total
        ) {
            LabeledContent {
                Text(count.wrappedValue, format: .number)
            } label: {
                Text(title)
            }
        }
    }
}
