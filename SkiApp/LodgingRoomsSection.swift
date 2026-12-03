import SwiftUI

struct LodgingRoomsSection: View {
    let trip: SkiTrip
    let rooms: [TripRoom]
    let onSave: ([TripRoom]) -> Bool

    @Environment(\.sharedPlanningAccess) private var access
    @State private var isAdding = false
    @State private var showSaveError = false

    var body: some View {
        Section {
            if rooms.isEmpty {
                Text("No rooms added yet.")
                    .foregroundStyle(.secondary)
            }

            ForEach(rooms) { room in
                roomRow(room)
            }

            if access?.isOrganizer != false {
                Button("Add Room", systemImage: "plus.circle") {
                    isAdding = true
                }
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
        .sheet(isPresented: $isAdding) {
            AddRoomForm { room in
                onSave(rooms + [room])
            }
        }
        .alert("Couldn’t Save Room Claim", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func roomRow(_ room: TripRoom) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(room.name, systemImage: "bed.double")
                .font(.headline)
            Text("Beds: \(room.beds)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TripSeatControls(
                trip: trip,
                members: room.occupants,
                assigned: Set(rooms.flatMap(\.occupants)),
                capacity: room.beds,
                joinTitle: "Join Room",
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

private struct AddRoomForm: View {
    let onSave: (TripRoom) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var beds = 1
    @State private var showSaveError = false

    private var roomName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Room name", text: $name)
                Stepper("Beds: \(beds)", value: $beds, in: 1...Int.max)
            }
            .peakPageBackground()
            .navigationTitle("Add Room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if onSave(TripRoom(name: roomName, beds: beds)) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(roomName.isEmpty)
                }
            }
            .alert("Couldn’t Save Room", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
