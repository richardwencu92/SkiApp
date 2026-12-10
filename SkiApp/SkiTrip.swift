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
    var communalItems: [CommunalItem]?
    var expenses: [TripExpense]?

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
        Self.dateLabel(from: startDate, to: endDate, locale: locale)
    }

    static func dateLabel(from start: Date, to end: Date, locale: Locale) -> String {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day().year().locale(locale)
        if Calendar.current.isDate(start, inSameDayAs: end) {
            return start.formatted(format)
        }
        return "\(start.formatted(format)) – \(end.formatted(format))"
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
    var ownerID: String?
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
    var hasSnowChains: Bool? = nil
    var isSample = false
    var passengerIDs: [UUID]?
    var costCents: Int64?
    var payerID: String?
}

struct TripLodging: Codable {
    var ownerID: String?
    var name = ""
    var address = ""
    var doorCode: String?
    var checkIn: Date
    var checkout: Date
    var notes = ""
    var rooms: [TripRoom]?
    var costCents: Int64?
    var payerID: String?
    var parkingSpots: Int?
    var isSkiInSkiOut: Bool?
    var checkInTime: String?
    var checkOutTime: String?
    var scannedCoverPhoto: Data?
}

struct TripRoom: Codable, Identifiable {
    struct BedCounts: Codable, Equatable {
        var full = 0
        var queen = 0
        var king = 0

        var total: Int { full + queen + king }
        var sleepingSpots: Int { full + 2 * (queen + king) }
    }

    var id = UUID()
    var name: String
    private(set) var beds: Int
    private(set) var bedCounts: BedCounts?
    private var claimedBy: UUID?
    private var occupantIDs: [UUID]?

    var sleepingSpots: Int { bedCounts?.sleepingSpots ?? beds }

    var occupants: [UUID] {
        get { occupantIDs ?? claimedBy.map { [$0] } ?? [] }
        set {
            occupantIDs = newValue
            claimedBy = nil
        }
    }

    init(name: String, bedCounts: BedCounts) {
        self.name = name
        // Keep the total readable by existing builds.
        self.beds = bedCounts.total
        self.bedCounts = bedCounts
    }

    mutating func updateBedCounts(_ counts: BedCounts) {
        beds = counts.total
        bedCounts = counts
    }
}

enum TripGearItem: Int, Codable, Identifiable {
    case skis = 0, boots = 1, poles = 2, helmet = 3, goggles = 4
    case gloves = 5, layers = 7, pass = 9, jacket = 10, snowPants = 11

    static let equipment: [Self] = [.skis, .boots, .poles, .helmet, .goggles]
    static let clothing: [Self] = [.gloves, .jacket, .snowPants, .layers]
    static let shareable = equipment + clothing

    var id: Self { self }
    var mask: Int { 1 << rawValue }
    var canRent: Bool { self == .skis || self == .boots || self == .poles || self == .helmet }

    var title: String {
        switch self {
        case .skis: "Ski or Snowboard"
        case .boots: "Boots"
        case .poles: "Poles"
        case .helmet: "Helmet"
        case .goggles: "Goggles"
        case .gloves: "Gloves or mittens"
        case .jacket: "Ski jacket"
        case .snowPants: "Snow pants"
        case .layers: "Base layers"
        case .pass: "Lift Tickets"
        }
    }

    var lendingTitles: [String] { self == .skis ? ["Skis", "Snowboard"] : [title] }

    func displayName(locale: Locale) -> String {
        String(localized: LocalizedStringResource(String.LocalizationValue(title), locale: locale))
    }
}

struct TripGearOffer: Codable, Identifiable {
    var id = UUID()
    var item: String
    var details: String
    var offeredBy: UUID
    var claimedBy: UUID?
    var checklistItem: TripGearItem? = nil

    func resolvedChecklistItem(locale: Locale) -> TripGearItem? {
        if let checklistItem { return checklistItem }
        let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
        if specificLendingTitle != nil ||
            "Skis or snowboard".localizedCaseInsensitiveCompare(name) == .orderedSame ||
            String(localized: "Skis or snowboard", locale: locale).localizedCaseInsensitiveCompare(name) == .orderedSame {
            return .skis
        }
        return TripGearItem.shareable.first {
            $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame ||
                $0.displayName(locale: locale).localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    var specificLendingTitle: String? {
        let name = item.trimmingCharacters(in: .whitespacesAndNewlines)
        return TripGearItem.skis.lendingTitles.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    func lendingTitle(locale: Locale) -> String {
        specificLendingTitle ?? resolvedChecklistItem(locale: locale)?.title ?? item
    }

    func lendingDisplayName(locale: Locale) -> String {
        if let specificLendingTitle {
            return String(localized: LocalizedStringResource(String.LocalizationValue(specificLendingTitle), locale: locale))
        }
        return resolvedChecklistItem(locale: locale)?.displayName(locale: locale) ?? item
    }

    static func borrowedMask(for person: UUID, in offers: [Self], locale: Locale) -> Int {
        offers.lazy.filter { $0.claimedBy == person }
            .compactMap { $0.resolvedChecklistItem(locale: locale) }
            .reduce(0) { $0 | $1.mask }
    }
}
