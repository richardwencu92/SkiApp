import Foundation
import MapKit

struct ResortForecastLocation {
    let latitude: Double
    let longitude: Double
    let isUnitedStates: Bool
    var elevation: Int? = nil

    static func resolve(_ resort: String) async throws -> Self? {
        if let known = ResortCatalog.forecastLocation(for: resort) { return known }

        guard let match = try await ResortCatalog.findResort(resort),
              let location = match.placemark.location else { return nil }
        return Self(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            isUnitedStates: match.placemark.isoCountryCode == "US"
        )
    }
}

extension ResortCatalog {
    static func findResort(_ resort: String) async throws -> MKMapItem? {
        let query = resort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.skiing])

        let response = try await MKLocalSearch(request: request).start()
        let matches = response.mapItems.filter { item in
            guard let name = item.name else { return false }
            let resortName = ResortCatalog.normalizedName(name)
            let queryName = ResortCatalog.normalizedName(query)
            return !resortName.isEmpty && !queryName.isEmpty &&
                (queryName == resortName || queryName.hasPrefix(resortName + " ") || resortName.hasPrefix(queryName + " "))
        }
        guard let match = matches.first, let location = match.placemark.location,
              matches.dropFirst().allSatisfy({ item in
                  item.placemark.location.map { $0.distance(from: location) < 15_000 } ?? false
              }) else { return nil }

        return match
    }
}

struct ListedSkiResort: Identifiable {
    let name: String
    let region: String
    let forecastLocation: ResortForecastLocation
    let aliases: [String]

    var id: String { name }

    init(_ name: String, _ region: String, latitude: Double, longitude: Double, aliases: [String] = []) {
        self.name = name
        self.region = region
        self.aliases = aliases
        forecastLocation = ResortForecastLocation(latitude: latitude, longitude: longitude, isUnitedStates: region != "BC")
    }
}

enum ResortCatalog {
    static let epic = [
        ListedSkiResort("Heavenly", "CA / NV", latitude: 38.9353, longitude: -119.9400, aliases: ["Heavenly Mountain Resort"]),
        ListedSkiResort("Kirkwood", "CA", latitude: 38.6840, longitude: -120.0680, aliases: ["Kirkwood Mountain Resort"]),
        ListedSkiResort("Northstar California", "CA", latitude: 39.2733, longitude: -120.1030, aliases: ["Northstar"]),
        ListedSkiResort("Stevens Pass", "WA", latitude: 47.7447, longitude: -121.0890, aliases: ["Stevens Pass Ski Area"]),
        ListedSkiResort("Whistler Blackcomb", "BC", latitude: 50.1083, longitude: -122.9425, aliases: ["Whistler", "Blackcomb"]),
    ]

    static let ikon = [
        ListedSkiResort("Alyeska Resort", "AK", latitude: 60.9705, longitude: -149.0982, aliases: ["Alyeska"]),
        ListedSkiResort("Big Bear Mountain Resort", "CA", latitude: 34.2267, longitude: -116.8600, aliases: ["Big Bear", "Bear Mountain"]),
        ListedSkiResort("Crystal Mountain", "WA", latitude: 46.9300, longitude: -121.4800),
        ListedSkiResort("Cypress Mountain", "BC", latitude: 49.3956, longitude: -123.2030, aliases: ["Cypress Mountain Ski Area"]),
        ListedSkiResort("June Mountain", "CA", latitude: 37.7683, longitude: -119.0906),
        ListedSkiResort("Mammoth Mountain", "CA", latitude: 37.6306, longitude: -119.0325, aliases: ["Mammoth"]),
        ListedSkiResort("Mt. Bachelor", "OR", latitude: 44.0030, longitude: -121.6770, aliases: ["Mount Bachelor"]),
        ListedSkiResort("Palisades Tahoe", "CA", latitude: 39.1960, longitude: -120.2350),
        ListedSkiResort("Panorama Mountain Resort", "BC", latitude: 50.4603, longitude: -116.2380),
        ListedSkiResort("RED Mountain", "BC", latitude: 49.1028, longitude: -117.8203, aliases: ["Red Mountain Resort"]),
        ListedSkiResort("Revelstoke Mountain Resort", "BC", latitude: 50.9542, longitude: -118.1540, aliases: ["Revelstoke"]),
        ListedSkiResort("Sierra-at-Tahoe", "CA", latitude: 38.8002, longitude: -120.0810),
        ListedSkiResort("SilverStar Mountain Resort", "BC", latitude: 50.3597, longitude: -119.0581, aliases: ["Silver Star Mountain Resort"]),
        ListedSkiResort("Snow Valley", "CA", latitude: 34.2234, longitude: -117.0370, aliases: ["Snow Valley Mountain Resort"]),
        ListedSkiResort("Sun Peaks Resort", "BC", latitude: 50.8939, longitude: -119.8930, aliases: ["Sun Peaks"]),
        ListedSkiResort("The Summit at Snoqualmie", "WA", latitude: 47.4240, longitude: -121.4160, aliases: ["Snoqualmie"]),
    ]

    static func normalizedName(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    static func listedResort(for rawName: String) -> ListedSkiResort? {
        let name = normalizedName(rawName)
        return (epic + ikon).first { resort in
            ([resort.name] + resort.aliases).contains { normalizedName($0) == name }
        }
    }

    static func region(for resort: String) -> String? {
        isBreckenridge(resort) ? "CO" : listedResort(for: resort)?.region
    }

    static func trailMap(for resort: String) -> URL? {
        let name = isBreckenridge(resort) ? "Breckenridge" : listedResort(for: resort)?.name
        return name.flatMap { trailMaps[$0] }.flatMap { URL(string: $0) }
    }

    private static let trailMaps = [
        "Alyeska Resort": "https://www.alyeskaresort.com/mountain-report-winter/",
        "Big Bear Mountain Resort": "https://www.bigbearmountainresort.com/mountain-information/trail-maps",
        "Breckenridge": "https://www.breckenridge.com/the-mountain/about-the-mountain/trail-map.aspx",
        "Crystal Mountain": "https://www.crystalmountainresort.com/the-mountain/trail-maps",
        "Cypress Mountain": "https://www.cypressmountain.com/trail-maps-and-stats",
        "Heavenly": "https://www.skiheavenly.com/the-mountain/about-the-mountain/trail-map.aspx",
        "June Mountain": "https://www.junemountain.com/mountain-information",
        "Kirkwood": "https://www.kirkwood.com/the-mountain/about-the-mountain/trail-map.aspx",
        "Mammoth Mountain": "https://www.mammothmountain.com/on-the-mountain",
        "Mt. Bachelor": "https://a725c0ff-6f19-46b5-b35b-f4ac31d08744.sites.bluedrop.cloud/the-mountain/maps/winter-lift-trail-map/",
        "Northstar California": "https://www.northstarcalifornia.com/the-mountain/about-the-mountain/trail-map.aspx",
        "Palisades Tahoe": "https://www.palisadestahoe.com/mountain-information/trail-maps",
        "Panorama Mountain Resort": "https://www.panoramaresort.com/public/while-you-are-here/map",
        "RED Mountain": "https://www.redresort.com/maps-stats/",
        "Revelstoke Mountain Resort": "https://www.revelstokemountainresort.com/discover/about/trail-maps/",
        "Sierra-at-Tahoe": "https://sierraattahoe.com/trail-map/",
        "SilverStar Mountain Resort": "https://www.skisilverstar.com/the-mountain/mountain-maps/winter-maps/",
        "Snow Valley": "https://www.bigbearmountainresort.com/mountain-information/trail-maps",
        "Stevens Pass": "https://www.stevenspass.com/the-mountain/about-the-mountain/trail-map.aspx",
        "Sun Peaks Resort": "https://www.sunpeaksresort.com/ski-ride/the-mountain/trail-maps-stats",
        "The Summit at Snoqualmie": "https://www.summitatsnoqualmie.com/trail-maps",
        "Whistler Blackcomb": "https://www.whistlerblackcomb.com/the-mountain/about-the-mountain/trail-map.aspx",
    ]

    private static func isBreckenridge(_ resort: String) -> Bool {
        ["breckenridge", "breckenridge ski resort", "breck"].contains(normalizedName(resort))
    }

    static func forecastLocation(for rawName: String) -> ResortForecastLocation? {
        if isBreckenridge(rawName) {
            return ResortForecastLocation(latitude: 39.48, longitude: -106.08, isUnitedStates: true, elevation: 3360)
        }
        return listedResort(for: rawName)?.forecastLocation
    }
}
