import Foundation

enum FlightScreenshotImport {
    struct Leg {
        let origin: String
        let destination: String
        let time: String?
        let airline: String?
        let date: Date?

        func apply(to flight: inout TripFlight) {
            flight.origin = origin
            flight.destination = destination
            if let time { flight.time = time }
            if let airline { flight.airline = airline }
            if let date { flight.date = date }
        }
    }

    struct Draft {
        var arrival: Leg?
        var departure: Leg?
        var hasFlights: Bool { arrival != nil || departure != nil }
    }

    static func parse(_ text: String, airportCodes: Set<String>, airlines: [String],
                      arrivalDate: Date?, departureDate: Date?) -> Draft {
        let codes = matches(#"\b[A-Z]{3}\b"#, in: text).filter(airportCodes.contains)
        let times = clockTimes(in: text)
        let carriers = airlines.filter { text.localizedCaseInsensitiveContains($0) }
        let airline = carriers.count == 1 ? carriers.first : nil
        let dates = matches(
            #"(?i)\b(?:\d{4}-\d{2}-\d{2}|(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?[ \t]+\d{1,2}(?:(?:,\s*|[ \t]+)\d{4})?)\b"#,
            in: text
        )

        guard codes.count == 2 || codes.count == 4, codes[0] != codes[1] else { return Draft() }
        if codes.count == 4 {
            // A four-airport sequence that isn't a reversal could be connecting flights.
            guard codes[0] == codes[3], codes[1] == codes[2] else { return Draft() }
            let arrivals = labelledTimes(in: text, label: arrivalLabel)
            let departures = labelledTimes(in: text, label: departureLabel)
            let airportTimes = clockTimesBesideAirports(in: text, codes: airportCodes)
            return Draft(
                arrival: Leg(origin: codes[0], destination: codes[1], time: (arrivals.count == 2 ? arrivals[0] : nil)
                                ?? airportTimes[1] ?? (times.count == 4 ? times[1] : nil),
                             airline: airline, date: dates.count == 2 ? day(dates[0], near: arrivalDate) : nil),
                departure: Leg(origin: codes[2], destination: codes[3], time: (departures.count == 2 ? departures[1] : nil)
                                ?? airportTimes[2] ?? (times.count == 4 ? times[2] : nil),
                               airline: airline, date: dates.count == 2 ? day(dates[1], near: departureDate) : nil)
            )
        }

        let date = dates.count == 1 ? dates[0] : nil
        let outboundDate = date.flatMap { day($0, near: arrivalDate) }
        let returnDate = date.flatMap { day($0, near: departureDate) }
        let isReturn = (returnDate != nil && returnDate == departureDate && outboundDate != arrivalDate) ||
            !matches(#"(?im)^\s*(?:return flight|return itinerary|inbound flight)\b"#, in: text).isEmpty
        let labelled = Set(labelledTimes(in: text, label: isReturn ? departureLabel : arrivalLabel))
        let timeIndex = isReturn ? 0 : 1
        let time = (labelled.count == 1 ? labelled.first : nil)
            ?? clockTimesBesideAirports(in: text, codes: airportCodes)[timeIndex]
            ?? (times.count == 2 ? times[timeIndex] : nil)
        let leg = Leg(origin: codes[0], destination: codes[1], time: time,
                      airline: airline, date: isReturn ? returnDate : outboundDate)
        return isReturn ? Draft(departure: leg) : Draft(arrival: leg)
    }

    private static let clockPattern = #"\b(?:[01]?\d|2[0-3]):[0-5]\d(?:\h*[AP]\.?\h*M\.?)?(?![\w:])"#
    private static let arrivalLabel = #"arriv(?:es|al|ing|e)|lands|landing"#
    private static let departureLabel = #"depart(?:s|ure|ing)?|takeoff"#

    private static func clockTimes(in text: String) -> [String] {
        matches("(?i)" + clockPattern, in: text).compactMap(wallClock)
    }

    private static func labelledTimes(in text: String, label: String) -> [String] {
        let pattern = #"(?i)\b(?:"# + label + #")\b(?:\h+time)?\h*[:–-]?\h*(?:\r?\n\h*)?"# + clockPattern
        return matches(pattern, in: text).compactMap { clockTimes(in: $0).first }
    }

    private static func clockTimesBesideAirports(in text: String, codes: Set<String>) -> [String?] {
        text.components(separatedBy: .newlines).flatMap { line -> [String?] in
            let airports = matches(#"\b[A-Z]{3}\b"#, in: line).filter(codes.contains)
            let times = clockTimes(in: line)
            guard airports.count == times.count else { return Array(repeating: nil, count: airports.count) }
            return times.map(Optional.some)
        }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    nonisolated private static func wallClock(_ value: String) -> String? {
        let fields = value.uppercased().filter { $0.isNumber || $0 == ":" }.split(separator: ":")
        guard fields.count == 2, var hour = Int(fields[0]), let minute = Int(fields[1]) else { return nil }
        if let period = value.uppercased().first(where: { $0 == "A" || $0 == "P" }) {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (period == "P" ? 12 : 0)
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    private static func day(_ value: String, near reference: Date?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        let year = reference.map { formatter.calendar.component(.year, from: $0) }
        let hasYear = !matches(#"\b\d{4}\b"#, in: value).isEmpty
        var input = value.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
        if !hasYear {
            guard let year else { return nil }
            input += " \(year)"
        }
        for format in ["yyyy-MM-dd", "MMM d yyyy", "MMMM d yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: input) { return date }
        }
        return nil
    }
}
