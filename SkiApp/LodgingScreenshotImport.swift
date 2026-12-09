import Foundation

struct LodgingScreenshotImport {
    let name: String?
    let address: String?
    let checkIn: Date?
    let checkOut: Date?
    let checkInTime: String?
    let checkOutTime: String?
    let total: String?

    var hasDetails: Bool {
        name != nil || address != nil || checkIn != nil || checkOut != nil ||
            checkInTime != nil || checkOutTime != nil || total != nil
    }

    init(text: String, checkInReference: Date, checkOutReference: Date, calendar: Calendar = .current) {
        name = Self.uniqueValue(
            #"(?im)^\h*(?:property(?:\h+name)?|hotel|accommodation)\h*(?::\h*|\n\h*)([^\r\n]{2,120})$"#, in: text
        )
        address = Self.uniqueValue(#"(?im)^\h*(?:(?:property|hotel)\h+)?address\h*(?::\h*|\n\h*)([^\r\n]+)$"#, in: text)
            ?? Self.detectAddress(in: text)
        let datePattern = #"([A-Za-z]{3,9}\h+\d{1,2}(?:(?:,\h*|\h+)\d{4})?|\d{4}-\d{2}-\d{2})\b"#
        let checkInText = Self.uniqueValue(#"(?im)^\h*check[- ]?in\h*:?\h*(?:\n\h*)?(?:[A-Za-z]{3,9},\h*)?"# + datePattern, in: text)
        let checkOutText = Self.uniqueValue(#"(?im)^\h*check[- ]?out\h*:?\h*(?:\n\h*)?(?:[A-Za-z]{3,9},\h*)?"# + datePattern, in: text)
        let start = checkInText.flatMap { Self.date($0, reference: checkInReference, calendar: calendar) }
        let end = checkOutText.flatMap { Self.date($0, reference: checkOutReference, calendar: calendar) }
        checkInTime = Self.time(label: #"check[- ]?in"#, in: text)
        checkOutTime = Self.time(label: #"check[- ]?out"#, in: text)
        if (end ?? checkOutReference) >= (start ?? checkInReference) {
            checkIn = start
            checkOut = end
        } else {
            checkIn = nil
            checkOut = nil
        }
        if text.range(of: #"(?i)\b(?:CAD|AUD|NZD|EUR|GBP|JPY|CHF|MXN)\b|[€£¥]"#, options: .regularExpression) == nil {
            total = Self.uniqueValue(
                #"(?im)^\h*(?:(?:estimated|grand|booking|reservation)\h+)?total(?:\h+(?:price|cost|amount))?\h*:?\s*(?:USD\h*\$?\h*|US\$\h*|\$\h*)(\d+(?:,\d{3})*(?:\.\d{2})?)(?:\h*USD)?\h*$"#,
                in: text
            )
        } else {
            total = nil
        }
    }

    private static func time(label: String, in text: String) -> String? {
        let clock = #"\b((?:[01]?\d|2[0-3]):[0-5]\d(?:\h*[AP]\.?M\.?)?|(?:0?[1-9]|1[0-2])\h*[AP]\.?M\.?)\b"#
        let prefix = #"(?im)^\h*"# + label + #"\b(?:\h+time)?\h*:?\h*(?:\n\h*)?"#
        guard let captured = uniqueValue(prefix + #"[^\r\n]*?"# + clock, in: text) else { return nil }
        let normalized = captured.uppercased().replacingOccurrences(of: ".", with: "")
            .filter { !$0.isWhitespace }
        let hasPeriod = normalized.hasSuffix("AM") || normalized.hasSuffix("PM")
        let clockText = hasPeriod ? String(normalized.dropLast(2)) : normalized
        let parts = clockText.split(separator: ":")
        guard let hours = parts.first.flatMap({ Int($0) }) else { return nil }
        let minutes = parts.dropFirst().first.flatMap { Int($0) } ?? 0
        if hasPeriod {
            guard (1...12).contains(hours) else { return nil }
            return String(format: "%02d:%02d", hours % 12 + (normalized.hasSuffix("PM") ? 12 : 0), minutes)
        }
        return String(format: "%02d:%02d", hours, minutes)
    }

    private static func uniqueValue(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { text[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let values = Set(matches.filter { !$0.isEmpty })
        return values.count == 1 ? values.first : nil
    }

    private static func detectAddress(in text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue) else { return nil }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range, in: text).map { text[$0].split(whereSeparator: \.isNewline).joined(separator: ", ") }
        }
        let values = Set(matches)
        return values.count == 1 ? values.first : nil
    }

    private static func date(_ text: String, reference: Date, calendar: Calendar) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        let input = text.replacingOccurrences(of: ",", with: "")
        let hasYear = input.range(of: #"\b\d{4}\b"#, options: .regularExpression) != nil
        let year = formatter.calendar.component(.year, from: reference)
        for format in ["yyyy-MM-dd", "MMM d yyyy", "MMMM d yyyy"] {
            formatter.dateFormat = format
            if let parsed = formatter.date(from: hasYear ? input : "\(input) \(year)") {
                return calendar.startOfDay(for: parsed)
            }
        }
        return nil
    }
}
