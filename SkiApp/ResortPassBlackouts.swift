import SwiftUI

enum ResortPassNetwork {
    case epic, ikon

    static func forResort(_ name: String) -> Self? {
        if ResortCatalog.isBreckenridge(name) { return .epic }
        guard let resort = ResortCatalog.listedResort(for: name) else { return nil }
        return ResortCatalog.passNetwork(for: resort)
    }

    var label: String { self == .epic ? "Epic" : "Ikon" }

    func source(for resort: String) -> URL {
        if usesIkonBonusCalendar(for: resort) {
            return URL(string: "https://www.ikonpass.com/en/bonus-mountain-program/")!
        }
        return source
    }

    private var source: URL {
        switch self {
        case .epic: URL(string: "https://www.epicpass.com/info/peak-restricted-dates.aspx")!
        case .ikon: URL(string: "https://www.ikonpass.com/en/shop-passes/ikon-base-pass")!
        }
    }

    func passNote(for resort: String) -> LocalizedStringKey {
        switch self {
        case .ikon:
            if usesIkonBonusCalendar(for: resort) {
                "Dates apply to Ikon Bonus Mountain access."
            } else if let resort = ResortCatalog.listedResort(for: resort),
               ResortCatalog.ikonBaseNames.contains(resort.name) {
                "Dates apply to Ikon Base Pass. Check your exact pass for access."
            } else {
                "Check your exact pass for access."
            }
        case .epic:
            switch ResortCatalog.listedResort(for: resort)?.name {
            case "Stevens Pass":
                "Includes Stevens Pass Select daytime restrictions and Restricted Epic Day Pass dates."
            case "Northstar California", "Kirkwood":
                "Includes Tahoe Value Pass Saturdays. Epic restrictions vary by pass."
            default:
                "Epic restrictions vary by pass. Check your exact pass for access."
            }
        }
    }

    func hasCalendar(for trip: SkiTrip) -> Bool {
        guard hasResortCalendar(for: trip.resort) else { return false }
        let calendar = Calendar(identifier: .gregorian)
        return (20261001...20270630).contains(dayKey(trip.startDate, calendar: calendar)) &&
            (20261001...20270630).contains(dayKey(trip.endDate, calendar: calendar))
    }

    func blackouts(for trip: SkiTrip) -> [Date] {
        guard hasResortCalendar(for: trip.resort) else { return [] }
        let calendar = Calendar(identifier: .gregorian)
        let start = dayKey(trip.startDate, calendar: calendar)
        let end = dayKey(trip.endDate, calendar: calendar)
        let resort = ResortCatalog.listedResort(for: trip.resort)?.name
        let ranges: [ClosedRange<Int>]
        switch self {
        case .ikon:
            ranges = [20261226...20261230, 20270116...20270117, 20270213...20270214]
        case .epic:
            let peak = [20261127...20261128, 20261226...20261231, 20270116...20270116, 20270213...20270214]
            if resort == "Stevens Pass" {
                ranges = peak + [
                    20261127...20261129, 20261205...20261206, 20261212...20261213, 20261219...20261220,
                    20270101...20270103, 20270109...20270110, 20270116...20270118, 20270123...20270124,
                    20270130...20270131, 20270206...20270207, 20270213...20270215, 20270220...20270221,
                    20270227...20270228, 20270306...20270307, 20270313...20270314,
                ]
            } else {
                ranges = peak
            }
        }

        let first = max(start, 20261001)
        let last = min(end, 20270630)
        guard first <= last, let firstDay = calendar.date(from: DateComponents(
            year: first / 10000, month: first / 100 % 100, day: first % 100
        )) else { return [] }

        let checksTahoeSaturdays = self == .epic && (resort == "Northstar California" || resort == "Kirkwood")
        var dates: [Date] = []
        var date = firstDay
        while dayKey(date, calendar: calendar) <= last {
            let key = dayKey(date, calendar: calendar)
            let tahoeSaturday = checksTahoeSaturdays && (20261101...20270430).contains(key)
                && calendar.component(.weekday, from: date) == 7
            if tahoeSaturday || ranges.contains(where: { $0.contains(key) }) { dates.append(date) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return dates
    }

    private func usesIkonBonusCalendar(for name: String) -> Bool {
        guard self == .ikon, let resort = ResortCatalog.listedResort(for: name) else { return false }
        return ResortCatalog.ikonBonusNames.contains(resort.name)
    }

    private func hasResortCalendar(for name: String) -> Bool {
        if self == .epic || usesIkonBonusCalendar(for: name) { return true }
        guard let resort = ResortCatalog.listedResort(for: name) else { return false }
        return ResortCatalog.ikonBaseNames.contains(resort.name)
    }

    private func dayKey(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }
}
