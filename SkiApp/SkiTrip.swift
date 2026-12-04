import Foundation

struct SkiTrip: Codable, Identifiable {
    var id = UUID()
    var name: String
    var resort: String
    var startDate: Date
    var endDate: Date
    var notes: String
    var participants: [TripParticipant]?
    var organizerLevel: SkiLevel?
    var flights: [UUID: TripFlights]?
    var rentals: [TripRental]?
    var lodging: TripLodging?
    var gearOffers: [TripGearOffer]?

    var isBreckenridge: Bool {
        let resort = resort.lowercased().split { !$0.isLetter }
        return resort.contains("breckenridge") || resort.contains("breck")
    }

    var capacity: Int? = nil
    var finalizedCosts: FinalizedTripCosts? = nil

    var goingCount: Int {
        1 + (participants ?? []).filter { $0.status == .going }.count
    }

    func dateLabel(locale: Locale = .current) -> String {
        let start = startDate.formatted(.dateTime.month(.abbreviated).day().year().locale(locale))
        let end = endDate.formatted(.dateTime.month(.abbreviated).day().year().locale(locale))
        return Calendar.current.isDate(startDate, inSameDayAs: endDate) ? start : "\(start) – \(end)"
    }

    var invitation: String {
        var message = "You're invited to \(name)!\n\nWhere: \(resort)\nWhen: \(dateLabel())"
        if !notes.isEmpty {
            message += "\n\n\(notes)"
        }
        return message + "\n\nReply if you can make it!"
    }
}

struct TripParticipant: Codable, Identifiable {
    var id = UUID()
    var name: String
    var status: RSVP = .invited
    var skiLevel: SkiLevel?
    var skiingLevel: String?
    var snowboardingLevel: String?

    enum RSVP: String, Codable, CaseIterable {
        case invited = "Invited"
        case going = "Going"
        case maybe = "Maybe"
        case declined = "Can’t make it"

        static let choices: [Self] = [.going, .maybe, .declined]

        var title: String { self == .declined ? "Can’t go" : rawValue }
    }
}

enum SkiLevel: String, Codable, CaseIterable {
    case greenCircle
    case blueSquare
    case blackDiamond
    case doubleBlackDiamond

    static func highest(of skiing: SkiLevel?, and snowboarding: SkiLevel?) -> SkiLevel? {
        allCases.last { $0 == skiing || $0 == snowboarding }
    }

    var title: String {
        switch self {
        case .greenCircle: "Green Circle"
        case .blueSquare: "Blue Square"
        case .blackDiamond: "Black Diamond"
        case .doubleBlackDiamond: "Double Black"
        }
    }
}

struct TripFlights: Codable {
    var arrival: TripFlight
    var departure: TripFlight
}

struct TripFlight: Codable, Equatable {
    var airline: String
    var origin: String
    var destination: String
    var time: String
    var date: Date? = nil

    mutating func normalize() {
        airline = airline.trimmingCharacters(in: .whitespacesAndNewlines)
        origin = origin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        destination = destination.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        time = time.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isComplete: Bool {
        !airline.isEmpty && !origin.isEmpty && !destination.isEmpty && !time.isEmpty
    }
}

struct TripRental: Codable, Identifiable {
    var id = UUID()
    var driver: String
    var vehicleType: String
    var seats: Int
    var hasAWD = false
    var hasSkiRack = false
    var isSample = false
    var passengerIDs: [UUID]?
    var costCents: Int64?
}

struct TripLodging: Codable {
    var name = ""
    var address = ""
    var checkIn: Date
    var checkout: Date
    var notes = ""
    var rooms: [TripRoom]?
    var costCents: Int64?
    var parkingSpots: Int?
}

struct TripRoom: Codable, Identifiable {
    var id = UUID()
    var name: String
    var beds: Int
    private var claimedBy: UUID?
    private var occupantIDs: [UUID]?

    var occupants: [UUID] {
        get { occupantIDs ?? claimedBy.map { [$0] } ?? [] }
        set {
            occupantIDs = newValue
            claimedBy = nil
        }
    }

    init(name: String, beds: Int) {
        self.name = name
        self.beds = beds
    }
}

struct TripGearOffer: Codable, Identifiable {
    var id = UUID()
    var item: String
    var details: String
    var offeredBy: UUID
    var claimedBy: UUID?
}
