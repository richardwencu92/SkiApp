import SwiftUI

struct TripTravelView: View {
    let trip: SkiTrip
    var onDelete: ((UUID) -> Bool)? = nil
    let onSave: (UUID, TripFlights) -> Bool

    @Environment(\.sharedPlanningAccess) private var access
    @State private var editor: FlightEditor?

    var body: some View {
        List {
            flightSection(for: "You", id: trip.id, sampleIndex: 0)
            ForEach(Array((trip.participants ?? []).enumerated()), id: \.element.id) { index, participant in
                flightSection(for: participant.name, id: participant.id, sampleIndex: index + 1)
            }
        }
        .peakPageBackground()
        .sheet(item: $editor) { editor in
            TripFlightForm(
                name: editor.name,
                flights: editor.flights,
                onDelete: editor.wasSaved ? onDelete.map { remove in { remove(editor.id) } } : nil
            ) { flights in
                onSave(editor.id, flights)
            }
        }
    }

    private func flightSection(for name: String, id: UUID, sampleIndex: Int) -> some View {
        let saved = trip.flights?[id]
        let flights = saved ?? (access == nil
            ? Self.samples[sampleIndex % Self.samples.count]
            : TripFlights(arrival: Self.emptyFlight, departure: Self.emptyFlight))

        return Section {
            if saved != nil || access == nil {
                flightRow("Arrival", flight: flights.arrival)
                flightRow("Departure", flight: flights.departure)
            } else {
                Text("No flights added yet.").foregroundStyle(.secondary)
            }
            if access == nil || access?.isOrganizer == true || id == trip.id {
                let isNew = saved == nil && access != nil
                Button(isNew ? "Add Flights" : "Edit Flights", systemImage: isNew ? "plus" : "pencil") {
                    editor = FlightEditor(id: id, name: name, flights: flights, wasSaved: saved != nil)
                }
            }
        } header: {
            if id == trip.id { Text("You") } else { Text(name) }
        } footer: {
            if saved == nil && access == nil {
                Text("Sample flights")
            }
        }
    }

    private func flightRow(_ direction: LocalizedStringKey, flight: TripFlight) -> some View {
        let badge = Self.airlineBadges[flight.airline.lowercased()]
        let color = badge?.color ?? .accentColor
        return HStack(spacing: 12) {
            Group {
                if let badge {
                    Text(badge.code).font(.caption2.bold())
                } else {
                    Image(systemName: "airplane")
                }
            }
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.12), in: .rect(cornerRadius: 9))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(direction)
                    .font(.headline)
                Text("\(flight.airline) · \(flight.origin) → \(flight.destination)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(flight.time)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private struct FlightEditor: Identifiable {
        let id: UUID
        let name: String
        let flights: TripFlights
        let wasSaved: Bool
    }

    private static let airlineBadges: [String: (code: String, color: Color)] = [
        "united": ("UA", .blue),
        "delta": ("DL", .red),
        "southwest": ("WN", .indigo)
    ]

    private static let emptyFlight = TripFlight(airline: "", origin: "", destination: "", time: "")

    private static let samples: [TripFlights] = [
        sample(airline: "United", airport: "SFO", arrival: "10:20 AM", departure: "5:45 PM"),
        sample(airline: "Delta", airport: "SEA", arrival: "11:05 AM", departure: "4:30 PM"),
        sample(airline: "Southwest", airport: "LAX", arrival: "12:15 PM", departure: "6:10 PM")
    ]

    private static func sample(airline: String, airport: String, arrival: String, departure: String) -> TripFlights {
        TripFlights(
            arrival: TripFlight(airline: airline, origin: airport, destination: "DEN", time: arrival),
            departure: TripFlight(airline: airline, origin: "DEN", destination: airport, time: departure)
        )
    }
}

private struct TripFlightForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripFlights
    @State private var showSaveError = false

    let name: String
    let onDelete: (() -> Bool)?
    let onSave: (TripFlights) -> Bool

    init(name: String, flights: TripFlights, onDelete: (() -> Bool)?, onSave: @escaping (TripFlights) -> Bool) {
        self.name = name
        self.onDelete = onDelete
        self.onSave = onSave
        _draft = State(initialValue: flights)
    }

    private var normalizedDraft: TripFlights {
        var flights = draft
        flights.arrival.normalize()
        flights.departure.normalize()
        return flights
    }

    var body: some View {
        NavigationStack {
            Form {
                flightFields("Arrival", flight: $draft.arrival)
                flightFields("Departure", flight: $draft.departure)
                if let onDelete {
                    Button("Delete Flights", role: .destructive) { finish(onDelete()) }
                }
            }
            .peakPageBackground()
            .navigationTitle("Flights for \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        finish(onSave(normalizedDraft))
                    }
                    .disabled(!normalizedDraft.arrival.isComplete || !normalizedDraft.departure.isComplete)
                }
            }
            .alert("Couldn’t Save Flights", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func finish(_ saved: Bool) {
        if saved {
            dismiss()
        } else {
            showSaveError = true
        }
    }

    private func flightFields(_ title: LocalizedStringKey, flight: Binding<TripFlight>) -> some View {
        Section(title) {
            TextField("Airline", text: flight.airline)
            TextField("Origin airport", text: flight.origin)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField("Destination airport", text: flight.destination)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField("Local time", text: flight.time)
        }
    }
}
