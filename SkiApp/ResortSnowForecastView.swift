import SwiftUI

struct ResortSnowForecastView: View {
    let resort: String
    let startDate: Date
    let endDate: Date

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var weatherIconHeight = 20.0
    @State private var forecast: Forecast?
    @State private var failure: ForecastFailure?
    @State private var location: ResortForecastLocation?
    @State private var refresh = 0

    private struct ForecastRequest: Equatable {
        let resort: String
        let days: [Date]
        let retry: Int
    }

    private static let slotCount = 5
    private static let dayCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func forecastDay(for date: Date) -> Date {
        let local = Calendar(identifier: .gregorian)
        return dayCalendar.date(from: local.dateComponents([.year, .month, .day], from: date)) ?? date
    }

    private var slots: [Date?] {
        let first = Self.forecastDay(for: startDate)
        let last = Self.forecastDay(for: endDate)
        return (0..<Self.slotCount).map { offset in
            guard let day = Self.dayCalendar.date(byAdding: .day, value: offset, to: first),
                  day <= last else { return nil }
            return day
        }
    }

    private var request: ForecastRequest {
        let today = Self.forecastDay(for: .now)
        let days = slots.compactMap { $0 }.filter {
            (0..<16).contains(Self.dayCalendar.dateComponents([.day], from: today, to: $0).day ?? -1)
        }
        return ForecastRequest(resort: resort, days: days, retry: refresh)
    }

    var body: some View {
        let request = request
        Group {
            forecastRow
                .task(id: request) { await load(request) }

            if let failure {
                Text(failure == .locationNotFound
                     ? "Couldn’t locate this ski resort. Check its name or add a region."
                     : "Live forecast is temporarily unavailable.")
                    .foregroundStyle(.secondary)
                Button("Retry Forecast", systemImage: "arrow.clockwise") {
                    refresh += 1
                }
            } else if forecast == nil && !request.days.isEmpty {
                ProgressView("Loading forecast")
            }

            if ResortCatalog.isBreckenridge(resort) {
                Link(destination: Self.reportURL) {
                    Label("Official Breckenridge Snow Report", systemImage: "arrow.up.right.square")
                }
            }
            if forecast?.source == .openMeteo {
                HStack {
                    Spacer()
                    Menu {
                        Link("Forecast by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                        Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                    } label: {
                        Label("Forecast by Open-Meteo", systemImage: "info.circle")
                            .labelStyle(.iconOnly)
                    }
                }
            } else if forecast?.source == .weatherService, let location {
                Link("Conditions forecast by the National Weather Service", destination: weatherPage(for: location))
                    .font(.caption)
            }
        }
    }

    private var forecastRow: some View {
        let dates = slots
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: Self.slotCount)) {
            ForEach(dates.indices, id: \.self) { index in
                let date = dates[index]
                let day = date.flatMap { date in forecast?.days.first { $0.date == date } }
                dayCard(day, date: date)
            }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
    }

    private func dayCard(_ day: Day?, date: Date?) -> some View {
        var weekday = Date.FormatStyle.dateTime.weekday(.abbreviated).locale(locale)
        weekday.timeZone = .gmt
        var dayOfMonth = Date.FormatStyle.dateTime.month(.defaultDigits).day().locale(locale)
        dayOfMonth.timeZone = .gmt

        let isUnavailable = day?.temperature == nil
        return VStack(spacing: 3) {
            Text(verbatim: date?.formatted(weekday) ?? "—")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: date?.formatted(dayOfMonth) ?? "—")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: isUnavailable ? "mountain.2.fill" : (day?.condition.icon ?? "cloud"))
                .font(.subheadline)
                .frame(height: weatherIconHeight)
                .foregroundStyle(isUnavailable ? Color.secondary : PeakTheme.accent)
                .accessibilityHidden(true)

            Group {
                if let temperature = day?.temperature {
                    Text("\(temperature, format: .number.precision(.fractionLength(0)))°F")
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            let condition = day?.condition ?? .unavailable
            let showsCondition = !isUnavailable && condition != .unavailable
            Text(showsCondition ? condition.title : " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .accessibilityHidden(!showsCondition)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .top)
        .background((isUnavailable ? Color.gray : PeakTheme.accent).opacity(0.09), in: Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHidden(date == nil)
    }

    private static let reportURL = URL(string: "https://www.breckenridge.com/the-mountain/mountain-conditions/snow-and-weather-report.aspx")!
    private enum ForecastFailure {
        case locationNotFound
        case serviceUnavailable
    }

    private func forecastURL(for location: ResortForecastLocation, start: String, end: String) -> URL {
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = [
            URLQueryItem(name: "latitude", value: String(location.latitude)),
            URLQueryItem(name: "longitude", value: String(location.longitude)),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max"),
            URLQueryItem(name: "temperature_unit", value: "fahrenheit"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "start_date", value: start),
            URLQueryItem(name: "end_date", value: end),
        ]
        if let elevation = location.elevation {
            url.queryItems?.append(URLQueryItem(name: "elevation", value: String(elevation)))
        }
        return url.url!
    }

    private func weatherPage(for location: ResortForecastLocation) -> URL {
        var url = URLComponents(string: "https://forecast.weather.gov/MapClick.php")!
        url.queryItems = [
            URLQueryItem(name: "lat", value: String(location.latitude)),
            URLQueryItem(name: "lon", value: String(location.longitude)),
        ]
        return url.url!
    }

    private func load(_ request: ForecastRequest) async {
        guard !Task.isCancelled else { return }
        forecast = nil
        failure = nil
        location = nil
        guard let start = request.days.first, let end = request.days.last else { return }
        let requestedDays = start...end
        do {
            let resolved = try await ResortForecastLocation.resolve(request.resort)
            try Task.checkCancellation()
            guard let resolved else {
                failure = .locationNotFound
                return
            }
            location = resolved
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = .gmt
            parser.dateFormat = "yyyy-MM-dd"

            do {
                let days = try await openMeteoDays(for: resolved, in: requestedDays, parser: parser)
                try Task.checkCancellation()
                forecast = Forecast(days: days, source: .openMeteo)
            } catch {
                try Task.checkCancellation()
                guard resolved.isUnitedStates else { throw error }
                let days = try await weatherServiceDays(for: resolved, in: requestedDays, parser: parser)
                try Task.checkCancellation()
                forecast = Forecast(days: days, source: .weatherService)
            }
        } catch {
            if !Task.isCancelled { failure = .serviceUnavailable }
        }
    }

    private func openMeteoDays(for location: ResortForecastLocation, in days: ClosedRange<Date>, parser: DateFormatter) async throws -> [Day] {
        let data = try await fetch(forecastURL(
            for: location, start: parser.string(from: days.lowerBound), end: parser.string(from: days.upperBound)
        ))
        let response = try JSONDecoder().decode(ForecastResponse.self, from: data).daily
        let samples = zip(zip(response.time, response.temperature_2m_max), response.weather_code).compactMap { sample, code -> Day? in
            guard let date = parser.date(from: sample.0), days.contains(date) else { return nil }
            return Day(date: date, temperature: sample.1, condition: Condition(code: code))
        }
        guard samples.contains(where: { $0.temperature != nil }) else {
            throw URLError(.cannotParseResponse)
        }
        return samples
    }

    private func weatherServiceDays(for location: ResortForecastLocation, in requestedDays: ClosedRange<Date>, parser: DateFormatter) async throws -> [Day] {
        let coordinates = "\(location.latitude.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(4)))),\(location.longitude.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(4))))"
        let point = URL(string: "https://api.weather.gov/points/\(coordinates)")!
        let pointData = try await fetch(point)
        let grid = try JSONDecoder().decode(WeatherPointResponse.self, from: pointData).properties.forecast
        let data = try await fetch(grid)
        let periods = try JSONDecoder().decode(WeatherResponse.self, from: data).properties.periods
        var seenDates = Set<String>()
        let dayKeys = periods.map { String($0.startTime.prefix(10)) }.filter { seenDates.insert($0).inserted }
        let days = dayKeys.compactMap { key -> Day? in
            let matches = periods.filter { $0.startTime.hasPrefix(key) }
            guard let period = matches.first(where: \.isDaytime) ?? matches.first,
                  let date = parser.date(from: key), requestedDays.contains(date) else { return nil }
            let temperature = period.temperature.map { value in
                period.temperatureUnit == "C" ? value * 1.8 + 32 : value
            }
            return Day(date: date, temperature: temperature, condition: Condition(summary: period.shortForecast))
        }
        guard days.contains(where: { $0.temperature != nil }) else { throw URLError(.cannotParseResponse) }
        return days
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("SkiApp forecast/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private struct Forecast {
        let days: [Day]
        let source: Source

        enum Source {
            case openMeteo
            case weatherService
        }
    }

    private struct Day {
        let date: Date
        let temperature: Double?
        let condition: Condition
    }

    private enum Condition {
        case clear, partlyCloudy, cloudy, fog, rain, snow, storm, unavailable

        init(code: Int?) {
            guard let code else {
                self = .unavailable
                return
            }
            switch code {
            case 0: self = .clear
            case 1, 2: self = .partlyCloudy
            case 3: self = .cloudy
            case 45, 48: self = .fog
            case 51...67, 80...82: self = .rain
            case 71...77, 85, 86: self = .snow
            case 95...99: self = .storm
            default: self = .unavailable
            }
        }

        init(summary: String) {
            let text = summary.lowercased()
            if text.contains("thunder") { self = .storm }
            else if text.contains("snow") { self = .snow }
            else if text.contains("rain") || text.contains("shower") { self = .rain }
            else if text.contains("fog") { self = .fog }
            else if text.contains("partly") { self = .partlyCloudy }
            else if text.contains("cloud") { self = .cloudy }
            else if text.contains("sunny") || text.contains("clear") { self = .clear }
            else { self = .unavailable }
        }

        var title: LocalizedStringKey {
            switch self {
            case .clear: "Clear"
            case .partlyCloudy: "Partly cloudy"
            case .cloudy: "Cloudy"
            case .fog: "Fog"
            case .rain: "Rain"
            case .snow: "Snow"
            case .storm: "Storm"
            case .unavailable: "Unavailable"
            }
        }

        var icon: String {
            switch self {
            case .clear: "sun.max.fill"
            case .partlyCloudy: "cloud.sun.fill"
            case .cloudy: "cloud.fill"
            case .fog: "cloud.fog.fill"
            case .rain: "cloud.rain.fill"
            case .snow: "cloud.snow.fill"
            case .storm: "cloud.bolt.rain.fill"
            case .unavailable: "cloud"
            }
        }
    }

    private struct ForecastResponse: Decodable {
        let daily: Daily

        struct Daily: Decodable {
            let time: [String]
            let temperature_2m_max: [Double?]
            let weather_code: [Int?]
        }
    }

    private struct WeatherPointResponse: Decodable {
        let properties: Properties

        struct Properties: Decodable {
            let forecast: URL
        }
    }

    private struct WeatherResponse: Decodable {
        let properties: Properties

        struct Properties: Decodable {
            let periods: [Period]
        }

        struct Period: Decodable {
            let startTime: String
            let isDaytime: Bool
            let temperature: Double?
            let temperatureUnit: String
            let shortForecast: String
        }
    }
}
