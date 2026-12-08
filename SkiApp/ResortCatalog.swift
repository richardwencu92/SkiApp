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
    let forecastLocation: ResortForecastLocation?
    let aliases: [String]

    var id: String { name }

    init(_ name: String, _ region: String, aliases: [String] = []) {
        self.name = name
        self.region = region
        self.aliases = aliases
        forecastLocation = nil
    }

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
        return resortsByName[name]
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

    static func isBreckenridge(_ resort: String) -> Bool {
        ["breckenridge", "breckenridge ski resort", "breck"].contains(normalizedName(resort))
    }

    static func forecastLocation(for rawName: String) -> ResortForecastLocation? {
        if isBreckenridge(rawName) {
            return ResortForecastLocation(latitude: 39.48, longitude: -106.08, isUnitedStates: true, elevation: 3360)
        }
        return listedResort(for: rawName)?.forecastLocation
    }
}

enum USResortRegion: String, CaseIterable, Identifiable {
    case pacific = "Pacific West"
    case rockies = "Rockies & Southwest"
    case midwest = "Midwest"
    case northeast = "Northeast"
    case midAtlantic = "Mid-Atlantic"
    case southeast = "Southeast"

    var id: Self { self }

    init?(state: String) {
        switch state {
        case "AK", "CA", "CA / NV", "NV", "OR", "WA": self = .pacific
        case "AZ", "CO", "ID", "MT", "NM", "UT", "WY": self = .rockies
        case "IA", "IL", "IN", "MI", "MN", "MO", "ND", "NE", "OH", "SD", "WI": self = .midwest
        case "CT", "MA", "MA / NY", "ME", "NH", "NY", "RI", "VT": self = .northeast
        case "MD", "NJ", "PA", "VA", "WV": self = .midAtlantic
        case "AL", "NC", "TN": self = .southeast
        default: return nil
        }
    }
}

extension ResortCatalog {
    static let usResorts = Dictionary(grouping: all.compactMap { resort -> (region: USResortRegion, resort: ListedSkiResort)? in
        guard popularUSResortNames.contains(resort.name),
              let region = USResortRegion(state: resort.region) else { return nil }
        return (region: region, resort: resort)
    }, by: \.region).mapValues { entries in
        entries.map(\.resort).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // Curated from public search-interest and skier-review lists, with regional favorites.
    // Only the picker uses this shortlist. Existing trips use the full catalog.
    private static let popularUSResortNames: Set<String> = [
        "Alyeska Resort",
        "Bear Valley",
        "Big Bear Mountain Resort",
        "Crystal Mountain",
        "Diamond Peak",
        "Dodge Ridge",
        "Heavenly",
        "June Mountain",
        "Kirkwood",
        "Lee Canyon",
        "Mammoth Mountain",
        "Mission Ridge",
        "Mountain High",
        "Mt. Bachelor",
        "Mt. Baker Ski Area",
        "Mt. Hood Meadows",
        "Mt. Hood Skibowl",
        "Mt. Rose Ski Tahoe",
        "Northstar California",
        "Palisades Tahoe",
        "Sierra-at-Tahoe",
        "Snow Summit",
        "Snow Valley",
        "Stevens Pass",
        "Sugar Bowl",
        "The Summit at Snoqualmie",
        "Timberline Lodge",
        "White Pass Ski Area",
        "Alta Ski Area",
        "Angel Fire Resort",
        "Arapahoe Basin",
        "Arizona Snowbowl",
        "Aspen Highlands",
        "Aspen Mountain",
        "Beaver Creek",
        "Big Sky Resort",
        "Bogus Basin",
        "Breckenridge",
        "Brighton Resort",
        "Brundage Mountain",
        "Buttermilk",
        "Copper Mountain",
        "Crested Butte",
        "Deer Valley Resort",
        "Eldora Mountain Resort",
        "Grand Targhee Resort",
        "Jackson Hole Mountain Resort",
        "Keystone",
        "Loveland Ski Area",
        "Monarch Mountain",
        "Park City Mountain",
        "Powder Mountain",
        "Purgatory Resort",
        "Schweitzer",
        "Ski Santa Fe",
        "Snowbasin",
        "Snowbird",
        "Snowmass",
        "Solitude Mountain Resort",
        "Steamboat",
        "Sun Valley",
        "Sundance Mountain Resort",
        "Taos Ski Valley",
        "Telluride",
        "Vail",
        "Whitefish Mountain Resort",
        "Winter Park Resort",
        "Wolf Creek Ski Area",
        "Afton Alps",
        "Boyne Mountain",
        "Crystal Mountain Michigan",
        "Granite Peak",
        "Lutsen Mountains",
        "Mount Bohemia",
        "The Highlands",
        "Attitash Mountain Resort",
        "Bretton Woods",
        "Cannon Mountain",
        "Gore Mountain",
        "Hunter Mountain",
        "Jay Peak",
        "Killington",
        "Loon Mountain",
        "Mount Snow",
        "Okemo Mountain Resort",
        "Smugglers' Notch",
        "Stowe Mountain Resort",
        "Stratton Mountain",
        "Sugarbush Resort",
        "Sugarloaf",
        "Sunday River",
        "Wachusett Mountain",
        "Whiteface Mountain",
        "Blue Mountain Resort",
        "Camelback Resort",
        "Seven Springs Mountain Resort",
        "Snowshoe Mountain",
        "Beech Mountain Resort",
        "Cataloochee Ski Area",
        "Sugar Mountain Resort",
    ]

    static func passNetwork(for resort: ListedSkiResort) -> ResortPassNetwork? {
        networkByName[resort.name]
    }

    private static let all = epic + moreEpic + ikon + moreIkon + ikonBonus + independent

    private static let resortsByName: [String: ListedSkiResort] = {
        let aliases = all.flatMap { resort in
            resort.aliases.map { (normalizedName($0), resort) }
        }
        // Keep canonical names ahead of aliases when two entries share a lookup key.
        let names = all.map { (normalizedName($0.name), $0) }
        return Dictionary(names + aliases, uniquingKeysWith: { first, _ in first })
    }()

    private static let networkByName: [String: ResortPassNetwork] = Dictionary(uniqueKeysWithValues:
        (epic + moreEpic).map { ($0.name, .epic) } + (ikon + moreIkon + ikonBonus).map { ($0.name, .ikon) }
    )

    // 2026/27 U.S. destinations: epicpass.com/regions.aspx and ikonpass.com/en/destinations.
    private static let moreEpic = [
        ListedSkiResort("Beaver Creek", "CO", aliases: ["Beaver Creek Resort"]),
        ListedSkiResort("Breckenridge", "CO", aliases: ["Breck", "Breckenridge Ski Resort"]),
        ListedSkiResort("Crested Butte", "CO", aliases: ["Crested Butte Mountain Resort"]),
        ListedSkiResort("Keystone", "CO", aliases: ["Keystone Resort"]),
        ListedSkiResort("Telluride", "CO", aliases: ["Telluride Ski Resort"]),
        ListedSkiResort("Vail", "CO", aliases: ["Vail Mountain"]),
        ListedSkiResort("Park City Mountain", "UT", aliases: ["Park City", "Canyons Village"]),
        ListedSkiResort("Afton Alps", "MN"), ListedSkiResort("Alpine Valley", "OH"),
        ListedSkiResort("Boston Mills", "OH"), ListedSkiResort("Brandywine", "OH"),
        ListedSkiResort("Hidden Valley Ski Area", "MO"), ListedSkiResort("Mad River Mountain", "OH"),
        ListedSkiResort("Mt. Brighton", "MI", aliases: ["Mount Brighton"]),
        ListedSkiResort("Paoli Peaks", "IN"), ListedSkiResort("Snow Creek", "MO"),
        ListedSkiResort("Wilmot Mountain", "WI"),
        ListedSkiResort("Attitash Mountain Resort", "NH", aliases: ["Attitash"]),
        ListedSkiResort("Crotched Mountain", "NH"), ListedSkiResort("Hunter Mountain", "NY"),
        ListedSkiResort("Mount Snow", "VT"), ListedSkiResort("Mount Sunapee", "NH"),
        ListedSkiResort("Okemo Mountain Resort", "VT", aliases: ["Okemo"]),
        ListedSkiResort("Stowe Mountain Resort", "VT", aliases: ["Stowe"]),
        ListedSkiResort("Wildcat Mountain", "NH"),
        ListedSkiResort("Big Boulder", "PA"), ListedSkiResort("Hidden Valley Resort", "PA"),
        ListedSkiResort("Jack Frost", "PA"), ListedSkiResort("Laurel Mountain", "PA"),
        ListedSkiResort("Liberty Mountain Resort", "PA"), ListedSkiResort("Roundtop Mountain Resort", "PA"),
        ListedSkiResort("Seven Springs Mountain Resort", "PA", aliases: ["Seven Springs"]),
        ListedSkiResort("Whitetail Resort", "PA"),
    ]

    private static let moreIkon = [
        ListedSkiResort("Snow Summit", "CA"), ListedSkiResort("Schweitzer", "ID"),
        ListedSkiResort("Alta Ski Area", "UT", aliases: ["Alta"]),
        ListedSkiResort("Arapahoe Basin", "CO", aliases: ["A-Basin", "A Basin"]),
        ListedSkiResort("Aspen Highlands", "CO"), ListedSkiResort("Aspen Mountain", "CO", aliases: ["Ajax"]),
        ListedSkiResort("Big Sky Resort", "MT", aliases: ["Big Sky"]),
        ListedSkiResort("Brighton Resort", "UT", aliases: ["Brighton"]),
        ListedSkiResort("Buttermilk", "CO"),
        ListedSkiResort("Copper Mountain", "CO", aliases: ["Copper Mountain Resort"]),
        ListedSkiResort("Deer Valley Resort", "UT", aliases: ["Deer Valley"]),
        ListedSkiResort("Eldora Mountain Resort", "CO", aliases: ["Eldora"]),
        ListedSkiResort("Jackson Hole Mountain Resort", "WY", aliases: ["Jackson Hole"]),
        ListedSkiResort("Snowbasin", "UT"), ListedSkiResort("Snowbird", "UT"),
        ListedSkiResort("Snowmass", "CO", aliases: ["Aspen Snowmass"]),
        ListedSkiResort("Solitude Mountain Resort", "UT", aliases: ["Solitude"]),
        ListedSkiResort("Steamboat", "CO", aliases: ["Steamboat Resort"]),
        ListedSkiResort("Sun Valley", "ID"), ListedSkiResort("Dollar Mountain", "ID"), ListedSkiResort("Taos Ski Valley", "NM"),
        ListedSkiResort("Winter Park Resort", "CO", aliases: ["Winter Park"]),
        ListedSkiResort("Boyne Mountain", "MI"), ListedSkiResort("Granite Peak", "WI"),
        ListedSkiResort("Lutsen Mountains", "MN"), ListedSkiResort("Snowriver Mountain Resort", "MI"),
        ListedSkiResort("The Highlands", "MI", aliases: ["Boyne Highlands"]),
        ListedSkiResort("Killington", "VT", aliases: ["Killington Resort", "Killington-Pico"]),
        ListedSkiResort("Loon Mountain", "NH"), ListedSkiResort("Pico Mountain", "VT"),
        ListedSkiResort("Stratton Mountain", "VT", aliases: ["Stratton"]),
        ListedSkiResort("Sugarbush Resort", "VT", aliases: ["Sugarbush"]),
        ListedSkiResort("Sugarloaf", "ME"), ListedSkiResort("Sunday River", "ME"),
        ListedSkiResort("Blue Mountain Resort", "PA", aliases: ["Blue Mountain"]),
        ListedSkiResort("Camelback Resort", "PA", aliases: ["Camelback"]),
        ListedSkiResort("Snowshoe Mountain", "WV", aliases: ["Snowshoe"]),
    ]

    // 2026/27 full Ikon Pass Bonus Mountain access.
    private static let ikonBonus = [
        ListedSkiResort("Cranmore Mountain Resort", "NH"),
        ListedSkiResort("Ski Butternut", "MA", aliases: ["Butternut"]),
        ListedSkiResort("Jiminy Peak", "MA"),
        ListedSkiResort("Caberfae Peaks", "MI"),
        ListedSkiResort("Crystal Ridge", "WI", aliases: ["The Rock Snowpark"]),
        ListedSkiResort("Devil's Head", "WI"),
        ListedSkiResort("Little Switzerland", "WI"),
        ListedSkiResort("Nordic Mountain", "WI"),
        ListedSkiResort("Buck Hill", "MN"),
        ListedSkiResort("Giants Ridge", "MN"),
        ListedSkiResort("Wild Mountain", "MN"),
        ListedSkiResort("Snowy Range", "WY", aliases: ["Snowy Range Ski Area"]),
        ListedSkiResort("Tamarack Resort", "ID"),
    ]

    static let ikonBonusNames = Set(ikonBonus.map(\.name))

    // Ikon Base Pass access differs from full Ikon Pass access.
    static let ikonBaseNames = Set((ikon + moreIkon).map(\.name)).subtracting([
        "Alta Ski Area", "Aspen Highlands", "Aspen Mountain", "Buttermilk",
        "Jackson Hole Mountain Resort", "Snowbasin", "Sun Valley", "Dollar Mountain",
    ])

    private static let independent = independentByState.flatMap { state, names in
        names.split(separator: "|").map { ListedSkiResort(String($0), state) }
    } + [
        ListedSkiResort("Catamount Mountain Resort", "MA / NY"),
    ]

    private static let independentByState = [
        "AK": "Arctic Valley|Eaglecrest|Hilltop Ski Area|Moose Mountain|Mount Aurora Skiland|Mount Eyak|Skeetawk",
        "AL": "Cloudmont Ski Resort",
        "AZ": "Arizona Snowbowl|Mount Lemmon Ski Valley|Sunrise Park Resort",
        "CA": "Alta Sierra|Badger Pass|Boreal Mountain|China Peak|Dodge Ridge|Donner Ski Ranch|Granlibakken|Homewood Mountain Resort|Bear Valley|Mt. Baldy Resort|Mountain High|Mount Shasta Ski Park|Soda Springs|Sugar Bowl|Tahoe Donner",
        "CO": "Cooper|Echo Mountain|Granby Ranch|Howelsen Hill|Kendall Mountain|Loveland Ski Area|Monarch Mountain|Powderhorn Mountain Resort|Purgatory Resort|Silverton Mountain|Sunlight Mountain Resort|Wolf Creek Ski Area",
        "CT": "Mohawk Mountain|Mount Southington|Powder Ridge Mountain Park|Ski Sundown",
        "IA": "Mt. Crescent|Seven Oaks Recreation|Sundown Mountain Resort",
        "ID": "Bogus Basin|Brundage Mountain|Cottonwood Butte|Kelly Canyon|Little Ski Hill|Lookout Pass|Lost Trail Powder Mountain|Magic Mountain Ski Resort|Pebble Creek|Pomerelle|Rotarun|Silver Mountain|Soldier Mountain",
        "IL": "Chestnut Mountain|Four Lakes Alpine Snowsports|Snowstar",
        "IN": "Perfect North Slopes",
        "MA": "Berkshire East|Blue Hills Ski Area|Bousquet Mountain|Nashoba Valley|Otis Ridge|Ski Bradford|Ski Ward|Wachusett Mountain",
        "MD": "Wisp Resort",
        "ME": "Baker Mountain|BigRock Mountain|Black Mountain of Maine|Camden Snow Bowl|Hermon Mountain|Lost Valley|Mount Abram|Pleasant Mountain|Powderhouse Hill|Quoggy Jo|Saddleback|Titcomb Mountain",
        "MI": "Alpine Valley Ski Area|Big Powderhorn Mountain|Bittersweet Ski Resort|Cannonsburg|Crystal Mountain Michigan|Hanson Hills|Hickory Hills|Marquette Mountain|Mont Ripley|Mount Bohemia|Mount Holly|Mount Holiday|Mount McSauba|Mount Zion|Mulligan's Hollow|Nub’s Nob|Otsego Resort|Pine Knob|Pine Mountain|Porcupine Mountains Ski Area|Shanty Creek Resort|Snow Snake|Swiss Valley|Treetops Resort",
        "MN": "Andes Tower Hills|Buena Vista|Chester Bowl|Coffee Mill|Detroit Mountain|Hyland Hills|Mount Kato|Mount Ski Gull|Powder Ridge|Spirit Mountain|Welch Village",
        "MT": "Bear Paw Ski Bowl|Blacktail Mountain|Bridger Bowl|Discovery Ski Area|Great Divide|Maverick Mountain|Montana Snowbowl|Red Lodge Mountain|Showdown Montana|Teton Pass Ski Resort|Turner Mountain|Whitefish Mountain Resort",
        "NC": "Appalachian Ski Mtn.|Beech Mountain Resort|Cataloochee Ski Area|Hatley Pointe|Sapphire Valley|Sugar Mountain Resort",
        "ND": "Bottineau Winter Park|Frost Fire Park|Huff Hills",
        "NH": "Arrowhead Recreation Area|Black Mountain|Bretton Woods|Campton Mountain|Cannon Mountain|Dartmouth Skiway|Granite Gorge|Gunstock Mountain Resort|King Pine|McIntyre Ski Area|Pats Peak|Ragged Mountain Resort|Waterville Valley|Whaleback Mountain",
        "NJ": "Big SNOW American Dream|Campgaw Mountain|Mountain Creek",
        "NM": "Angel Fire Resort|Pajarito Mountain|Red River Ski & Summer Area|Sandia Peak|Sipapu Ski & Summer Resort|Ski Apache|Ski Cloudcroft|Ski Santa Fe",
        "NV": "Diamond Peak|Lee Canyon|Mt. Rose Ski Tahoe",
        "NY": "Belleayre Mountain|Bristol Mountain|Buffalo Ski Center|Dry Hill|Gore Mountain|Greek Peak|Holiday Valley|HoliMont|Kissing Bridge|Labrador Mountain|Maple Ski Ridge|McCauley Mountain|Mount Peter|Oak Mountain|Plattekill Mountain|Powder Mills Park|Snow Ridge|Song Mountain|Swain Resort|Thunder Ridge|Titus Mountain|West Mountain|Whiteface Mountain|Willard Mountain|Windham Mountain Club|Woods Valley",
        "OH": "Snow Trails",
        "OR": "Anthony Lakes|Cooper Spur|Ferguson Ridge|Hoodoo Ski Area|Mt. Ashland|Mt. Hood Meadows|Mt. Hood Skibowl|Summit Pass|Timberline Lodge|Warner Canyon|Willamette Pass",
        "PA": "Bear Creek Mountain Resort|Blue Knob|Boyce Park|Elk Mountain|Montage Mountain|Mount Pleasant of Edinboro|Ski Big Bear at Masthope Mountain|Shawnee Mountain Ski Area|Spring Mountain Adventures|Tussey Mountain",
        "RI": "Yawgoo Valley",
        "SD": "Great Bear Ski Valley|Terry Peak",
        "TN": "Ober Mountain",
        "UT": "Beaver Mountain|Brian Head Resort|Cherry Peak|Eagle Point Resort|Nordic Valley|Powder Mountain|Sundance Mountain Resort|Woodward Park City",
        "VA": "Bryce Resort|Massanutten Resort|The Omni Homestead|Wintergreen Resort",
        "VT": "Bolton Valley|Bromley Mountain|Burke Mountain|Cochran's Ski Area|Jay Peak|Mad River Glen|Magic Mountain|Middlebury Snowbowl|Northeast Slopes|Quechee Ski Hill|Saskadena Six|Smugglers' Notch",
        "WA": "49 Degrees North|Badger Mountain|Bluewood|Echo Valley|Hurricane Ridge|Leavenworth Ski Hill|Loup Loup Ski Bowl|Mission Ridge|Mt. Baker Ski Area|Mt. Spokane Ski & Snowboard Park|Sitzmark|White Pass Ski Area",
        "WI": "Alpine Valley Resort|Bruce Mound|Cascade Mountain|Christie Mountain|Christmas Mountain Village|Grand Geneva|Heiliger Huegel|Mont du Lac|Mount Ashwabay|Mount La Crosse|Powers Bluff|Standing Rocks|Sunburst|Trollhaugen|Tyrol Basin|Whitecap Mountains",
        "WV": "Canaan Valley Resort|Timberline Mountain|Winterplace Ski Resort",
        "WY": "Antelope Butte|Grand Targhee Resort|Hogadon Basin|Meadowlark Ski Lodge|Pine Creek|Sleeping Giant|Snow King Mountain|White Pine",
    ]
}
