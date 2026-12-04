import SwiftUI

struct TripSeatControls: View {
    let trip: SkiTrip
    let members: [UUID]
    let assigned: Set<UUID>
    let capacity: Int
    let joinTitle: LocalizedStringKey
    let leaveTitle: LocalizedStringKey
    var reservedSpots = 0
    let onChange: ([UUID]) -> Void

    @Environment(\.sharedPlanningAccess) private var access
    @EnvironmentObject private var account: GoogleAccount

    private var availablePeople: [UUID] {
        ([trip.id] + (trip.participants ?? []).map(\.id)).filter { canAssign($0) && !assigned.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(members.count + reservedSpots) of \(capacity + reservedSpots) spots filled")
                .font(.footnote)
                .foregroundStyle(.secondary)

            ForEach(members, id: \.self) { id in
                Label { name(for: id) } icon: { Image(systemName: "person.fill") }
                    .font(.subheadline)
            }

            if members.count < capacity && !availablePeople.isEmpty {
                Menu(joinTitle, systemImage: "person.badge.plus") {
                    ForEach(availablePeople, id: \.self) { id in
                        Button {
                            guard members.count < capacity, !assigned.contains(id) else { return }
                            onChange(members + [id])
                        } label: {
                            name(for: id)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }

            let removablePeople = members.filter(canAssign)
            if !removablePeople.isEmpty {
                Menu(leaveTitle, systemImage: "person.badge.minus") {
                    ForEach(removablePeople, id: \.self) { id in
                        Button {
                            onChange(members.filter { $0 != id })
                        } label: {
                            name(for: id)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func canAssign(_ id: UUID) -> Bool {
        access?.isOrganizer != false || id == trip.id
    }

    private func name(for id: UUID) -> Text {
        if id == trip.id {
            let name = account.effectiveDisplayName
            return name.isEmpty ? Text("You") : Text(verbatim: name)
        }
        if let person = trip.participants?.first(where: { $0.id == id }) {
            return Text(verbatim: person.name)
        }
        return Text("Unknown participant")
    }
}
