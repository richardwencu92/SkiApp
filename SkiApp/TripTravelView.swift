import SwiftUI

struct TripTravelView: View {
    @Environment(\.locale) private var locale
    let trip: SkiTrip
    var onDelete: ((UUID) -> Bool)? = nil
    let onSave: (UUID, TripFlights) -> Bool

    @Environment(\.sharedPlanningAccess) private var access
    @EnvironmentObject private var account: GoogleAccount
    @State private var editor: FlightEditor?

    var body: some View {
        List {
            flightSection(for: access?.displayName ?? account.effectiveDisplayName, id: trip.id, sampleIndex: 0)
            ForEach(Array((trip.participants ?? []).enumerated()), id: \.element.id) { index, participant in
                flightSection(for: participant.name, id: participant.id, sampleIndex: index + 1)
            }
        }
        .peakPageBackground()
        .sheet(item: $editor) { editor in
            TripFlightForm(
                name: editor.name,
                flights: editor.flights,
                arrivalDate: trip.startDate,
                departureDate: trip.endDate,
                autofillsReturn: !editor.wasSaved,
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
                flightRow("Arrival", flight: flights.arrival, timeAirport: flights.arrival.destination)
                flightRow("Departure", flight: flights.departure, timeAirport: flights.departure.origin)
            } else {
                Text("No flights added yet.").foregroundStyle(.secondary)
            }
            if access == nil || access?.isOrganizer == true || id == trip.id {
                let isNew = saved == nil && access != nil
                Button(isNew ? "Add Flights" : "Edit Flights", systemImage: isNew ? "plus" : "pencil") {
                    editor = FlightEditor(id: id, name: name.isEmpty ? String(localized: "You") : name, flights: flights, wasSaved: saved != nil)
                }
            }
        } header: {
            if name.isEmpty { Text("You") } else { Text(verbatim: name) }
        } footer: {
            if saved == nil && access == nil {
                Text("Sample flights")
            }
        }
    }

    private func flightRow(_ direction: LocalizedStringKey, flight: TripFlight, timeAirport: String) -> some View {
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
            VStack(alignment: .trailing, spacing: 3) {
                Text(FlightClock.label(flight.time, locale: locale))
                    .font(.subheadline.monospacedDigit())
                if let date = flight.date {
                    Text(FlightCalendar.label(date, locale: locale))
                        .font(.caption)
                }
                Text(FlightClock.localTimeLabel(for: timeAirport))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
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
    @State private var lastSuggestedReturn: TripFlight?

    let name: String
    let autofillsReturn: Bool
    let onDelete: (() -> Bool)?
    let onSave: (TripFlights) -> Bool

    init(
        name: String,
        flights: TripFlights,
        arrivalDate: Date,
        departureDate: Date,
        autofillsReturn: Bool,
        onDelete: (() -> Bool)?,
        onSave: @escaping (TripFlights) -> Bool
    ) {
        self.name = name
        self.autofillsReturn = autofillsReturn
        self.onDelete = onDelete
        self.onSave = onSave
        var draft = flights
        draft.arrival.date = flights.arrival.date ?? FlightCalendar.tripDay(arrivalDate)
        draft.departure.date = flights.departure.date ?? FlightCalendar.tripDay(departureDate)
        _draft = State(initialValue: draft)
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
                flightFields("Arrival", flight: $draft.arrival, timeAirport: draft.arrival.destination)
                flightFields("Departure", flight: $draft.departure, timeAirport: draft.departure.origin)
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
            .onChange(of: draft.arrival, initial: true) { _, arrival in
                suggestReturn(from: arrival)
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

    private func suggestReturn(from arrival: TripFlight) {
        guard autofillsReturn else { return }
        var arrival = arrival
        arrival.normalize()
        guard arrival.isComplete else { return }
        let suggestion = TripFlight(
            airline: arrival.airline,
            origin: arrival.destination,
            destination: arrival.origin,
            time: ""
        )
        if draft.departure.airline.isEmpty || draft.departure.airline == lastSuggestedReturn?.airline {
            draft.departure.airline = suggestion.airline
        }
        if draft.departure.origin.isEmpty || draft.departure.origin == lastSuggestedReturn?.origin {
            draft.departure.origin = suggestion.origin
        }
        if draft.departure.destination.isEmpty || draft.departure.destination == lastSuggestedReturn?.destination {
            draft.departure.destination = suggestion.destination
        }
        lastSuggestedReturn = suggestion
    }

    private func flightFields(_ title: LocalizedStringKey, flight: Binding<TripFlight>, timeAirport: String) -> some View {
        Section(title) {
            FlightAirlineField(airline: flight.airline)
            FlightAirportField(title: "Origin airport", airport: flight.origin)
            FlightAirportField(title: "Destination airport", airport: flight.destination)
            DatePicker("Flight Date", selection: Binding(
                get: { flight.date.wrappedValue ?? FlightCalendar.tripDay(.now) },
                set: { flight.date.wrappedValue = FlightCalendar.calendar.startOfDay(for: $0) }
            ), displayedComponents: .date)
            .environment(\.calendar, FlightCalendar.calendar)
            .environment(\.timeZone, FlightCalendar.calendar.timeZone)
            FlightTimeField(time: flight.time, airport: timeAirport)
        }
    }
}

private struct FlightAirlineField: View {
    @Binding var airline: String
    @State private var enteringOther = false

    private static let airlines = [
        "Air Canada", "Air France", "Air New Zealand", "Alaska Airlines", "American Airlines",
        "ANA", "British Airways", "Delta", "Frontier Airlines", "Hawaiian Airlines",
        "Japan Airlines", "JetBlue", "KLM", "Lufthansa", "Porter Airlines", "Qantas",
        "Southwest", "Spirit Airlines", "Sun Country Airlines", "United", "WestJet",
    ]

    private var isCustom: Bool { !airline.isEmpty && !Self.airlines.contains(airline) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Airline") {
                Menu {
                    ForEach(Self.airlines, id: \.self) { option in
                        Button(option) {
                            airline = option
                            enteringOther = false
                        }
                    }
                    Button("Other Airline") {
                        if !isCustom { airline = "" }
                        enteringOther = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        if airline.isEmpty { Text("Select Airline") } else { Text(airline) }
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.borderless)
            }
            if enteringOther || isCustom {
                TextField("Airline name", text: $airline)
                    .textInputAutocapitalization(.words)
            }
        }
    }
}

private struct FlightAirportField: View {
    let title: LocalizedStringKey
    @Binding var airport: String
    @FocusState private var focused: Bool

    private var matches: [Airport] {
        let query = airport.trimmingCharacters(in: .whitespacesAndNewlines)
        guard focused, !query.isEmpty else { return [] }
        let codeMatches = Self.airports.filter { $0.code.hasPrefix(query.uppercased()) }
        let otherMatches = Self.airports.filter {
            !$0.code.hasPrefix(query.uppercased()) && $0.name.localizedCaseInsensitiveContains(query)
        }
        return Array((codeMatches + otherMatches).prefix(5))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(title, text: $airport)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)

            ForEach(matches, id: \.code) { match in
                Divider()
                Button {
                    airport = match.code
                    focused = false
                } label: {
                    LabeledContent(match.code, value: match.name)
                        .font(.subheadline)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private struct Airport {
        let code: String
        let name: String
    }

    private static let airports = [
        ("ABQ", "Albuquerque"), ("ANC", "Anchorage"), ("ASE", "Aspen"),
        ("ATL", "Atlanta"), ("AUS", "Austin"), ("BOS", "Boston"), ("BZN", "Bozeman"),
        ("CDG", "Paris Charles de Gaulle"), ("DEN", "Denver"), ("DFW", "Dallas Fort Worth"),
        ("DTW", "Detroit"), ("EGE", "Eagle County / Vail"), ("EWR", "Newark"),
        ("FAT", "Fresno"), ("FCA", "Glacier Park / Kalispell"), ("GEG", "Spokane"),
        ("GJT", "Grand Junction"), ("GUC", "Gunnison / Crested Butte"),
        ("HDN", "Hayden / Steamboat Springs"), ("HND", "Tokyo Haneda"), ("IAD", "Washington Dulles"),
        ("IAH", "Houston Intercontinental"), ("ICN", "Seoul Incheon"), ("IDA", "Idaho Falls"),
        ("JAC", "Jackson Hole"), ("JFK", "New York John F. Kennedy"), ("LAS", "Las Vegas"),
        ("LAX", "Los Angeles"), ("LGA", "New York LaGuardia"), ("LHR", "London Heathrow"),
        ("LWS", "Lewiston"), ("MCO", "Orlando"), ("MDW", "Chicago Midway"), ("MIA", "Miami"),
        ("MMH", "Mammoth Yosemite"), ("MSP", "Minneapolis–Saint Paul"), ("NRT", "Tokyo Narita"),
        ("OAK", "Oakland"), ("ORD", "Chicago O’Hare"), ("PDX", "Portland"),
        ("PHL", "Philadelphia"), ("PHX", "Phoenix"), ("PSP", "Palm Springs"),
        ("RDM", "Redmond / Bend"), ("RNO", "Reno–Tahoe"), ("SAN", "San Diego"),
        ("SEA", "Seattle–Tacoma"), ("SFO", "San Francisco"), ("SJC", "San José"),
        ("SLC", "Salt Lake City"), ("SMF", "Sacramento"), ("SNA", "Orange County / John Wayne"),
        ("YEG", "Edmonton"), ("YKA", "Kamloops"), ("YLW", "Kelowna"), ("YUL", "Montréal"),
        ("YVR", "Vancouver"), ("YXC", "Cranbrook"), ("YYC", "Calgary"), ("YYZ", "Toronto Pearson"),
        ("ZRH", "Zurich"),
    ].map { Airport(code: $0.0, name: $0.1) }
}

private struct FlightTimeField: View {
    @Environment(\.locale) private var locale
    @Binding var time: String
    let airport: String
    @State private var selectedTime = Date()
    @State private var showingPicker = false

    var body: some View {
        LabeledContent(FlightClock.localTimeLabel(for: airport)) {
            Button {
                selectedTime = FlightClock.parse(time, locale: locale) ?? FlightClock.defaultTime
                showingPicker = true
            } label: {
                Text(time.isEmpty ? String(localized: "Select Time", locale: locale) : FlightClock.label(time, locale: locale))
            }
            .buttonStyle(.borderless)
        }
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                DatePicker("Local time", selection: $selectedTime, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .environment(\.timeZone, FlightClock.timeZone)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(FlightClock.localTimeLabel(for: airport))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingPicker = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                time = FlightClock.encode(selectedTime)
                                showingPicker = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium])
        }
    }
}

private enum FlightCalendar {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = FlightClock.timeZone
        return calendar
    }

    // Preserve the trip's displayed calendar day without converting it to an airport timestamp.
    static func tripDay(_ date: Date) -> Date {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    static func label(_ date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }
}

private enum FlightClock {
    static func localTimeLabel(for airport: String) -> LocalizedStringKey {
        let code = airport.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return code.isEmpty ? "Local time" : "\(code) local time"
    }

    static let timeZone = TimeZone(secondsFromGMT: 0)!

    static var defaultTime: Date {
        let local = formatter(locale: Locale(identifier: "en_US_POSIX"))
        local.timeZone = .current
        local.dateFormat = "HH:mm"
        return parse(local.string(from: .now), locale: local.locale) ?? .now
    }

    // Store wall-clock time without tying it to the device or airport time zone.
    static func parse(_ value: String, locale: Locale) -> Date? {
        let canonical = formatter(locale: Locale(identifier: "en_US_POSIX"))
        canonical.dateFormat = "HH:mm"
        if let time = canonical.date(from: value), canonical.string(from: time) == value { return time }

        let local = formatter(locale: locale)
        local.timeStyle = .short
        if let time = local.date(from: value) { return time }

        canonical.dateFormat = "h:mm a"
        return canonical.date(from: value)
    }

    static func label(_ value: String, locale: Locale) -> String {
        guard let time = parse(value, locale: locale) else { return value }
        let display = formatter(locale: locale)
        display.timeStyle = .short
        return display.string(from: time)
    }

    static func encode(_ time: Date) -> String {
        let canonical = formatter(locale: Locale(identifier: "en_US_POSIX"))
        canonical.dateFormat = "HH:mm"
        return canonical.string(from: time)
    }

    private static func formatter(locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        return formatter
    }
}
