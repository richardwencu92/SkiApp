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

    enum RSVP: String, Codable, CaseIterable {
        case invited = "Invited"
        case going = "Going"
        case declined = "Can’t make it"
    }
}

enum SkiLevel: String, Codable, CaseIterable {
    case greenCircle
    case blueSquare
    case blackDiamond
    case doubleBlackDiamond

    var title: String {
        switch self {
        case .greenCircle: "Green Circle"
        case .blueSquare: "Blue Square"
        case .blackDiamond: "Black Diamond"
        case .doubleBlackDiamond: "Double Black Diamond"
        }
    }
}

struct TripFlights: Codable {
    var arrival: TripFlight
    var departure: TripFlight
}

struct TripFlight: Codable {
    var airline: String
    var origin: String
    var destination: String
    var time: String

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
}

struct TripLodging: Codable {
    var name = ""
    var address = ""
    var checkIn: Date
    var checkout: Date
    var notes = ""
}
