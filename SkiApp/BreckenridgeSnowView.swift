import SwiftUI

struct BreckenridgeSnowView: View {
    let isSupported: Bool

    @Environment(\.locale) private var locale
    @State private var forecast: Forecast?
    @State private var failure: String?
    @State private var refresh = 0

    var body: some View {
        Section {
            forecastRow
                .task(id: refresh) { await load() }

            if !isSupported {
                Text("Forecasts are currently available for Breckenridge trips.")
                    .foregroundStyle(.secondary)
            } else if let failure {
                Text("Live forecast is temporarily unavailable.")
                    .foregroundStyle(.secondary)
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry Forecast", systemImage: "arrow.clockwise") {
                    refresh += 1
                }
            } else if forecast == nil {
                ProgressView("Loading forecast")
            }

            if isSupported {
                Link(destination: Self.reportURL) {
                    Label("Official Breckenridge Snow Report", systemImage: "arrow.up.right.square")
                }
            }
        } header: {
            Text(isSupported ? "Breckenridge Snow Forecast" : "Snow Forecast")
        } footer: {
            switch forecast?.source {
            case .openMeteo:
                Link("Forecast by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
            case .weatherService:
                Link("Conditions forecast by the National Weather Service", destination: Self.weatherPage)
            case nil:
                EmptyView()
            }
        }
    }

    private var forecastRow: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 5),
            alignment: .center
        ) {
            ForEach(0..<5) { index in
                let day = forecast?.days.indices.contains(index) == true ? forecast?.days[index] : nil
                dayCard(day, placeholderIndex: index)
            }
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
    }

    private func dayCard(_ day: Day?, placeholderIndex: Int) -> some View {
        let date = day?.date ?? Calendar.current.date(byAdding: .day, value: placeholderIndex, to: .now) ?? .now

        let isUnavailable = day?.temperature == nil
        return VStack(spacing: 7) {
            Text(date, format: .dateTime.weekday(.abbreviated).locale(locale))
                .font(.caption.weight(.semibold))
            Image(systemName: isUnavailable ? "mountain.2.fill" : (day?.condition.icon ?? "cloud"))
                .font(.title3)
                .foregroundStyle(isUnavailable ? Color.secondary : PeakTheme.accent)
                .accessibilityHidden(true)

            if let temperature = day?.temperature {
                Text("\(temperature, format: .number.precision(.fractionLength(0)))°F")
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("—")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Text(day?.condition.title ?? "Unavailable")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 101, alignment: .top)
        .background((isUnavailable ? Color.gray : PeakTheme.accent).opacity(0.09), in: .rect(cornerRadius: 11))
        .accessibilityElement(children: .combine)
    }

    private static let reportURL = URL(string: "https://www.breckenridge.com/the-mountain/mountain-conditions/snow-and-weather-report.aspx")!
    private static let forecastURL = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=39.48&longitude=-106.08&elevation=3360&daily=weather_code,temperature_2m_max&temperature_unit=fahrenheit&timezone=America%2FDenver&forecast_days=5")!
    private static let weatherURL = URL(string: "https://api.weather.gov/gridpoints/BOU/24,53/forecast")!
    private static let weatherPage = URL(string: "https://forecast.weather.gov/MapClick.php?lat=39.48&lon=-106.08")!

    private func load() async {
        guard isSupported, forecast == nil else { return }
        failure = nil
        let dateParser = DateFormatter()
        dateParser.locale = Locale(identifier: "en_US_POSIX")
        dateParser.dateFormat = "yyyy-MM-dd"

        do {
            let data = try await fetch(Self.forecastURL)
            let response = try JSONDecoder().decode(ForecastResponse.self, from: data).daily
            let days = zip(zip(response.time, response.temperature_2m_max), response.weather_code).compactMap { dateAndTemp, code -> Day? in
                guard let date = dateParser.date(from: dateAndTemp.0) else { return nil }
                return Day(date: date, temperature: dateAndTemp.1, condition: Condition(code: code))
            }
            guard days.count == 5, days.contains(where: { $0.temperature != nil }) else {
                throw URLError(.cannotParseResponse)
            }
            forecast = Forecast(days: days, source: .openMeteo)
        } catch {
            guard !Task.isCancelled else { return }
            do {
                let data = try await fetch(Self.weatherURL)
                let response = try JSONDecoder().decode(WeatherResponse.self, from: data)
                let periods = response.properties.periods
                let dateKeys = periods.map { String($0.startTime.prefix(10)) }
                var seenDates = Set<String>()
                let days = dateKeys.filter { seenDates.insert($0).inserted }.prefix(5).compactMap { key -> Day? in
                    let matches = periods.filter { $0.startTime.hasPrefix(key) }
                    guard let period = matches.first(where: \.isDaytime) ?? matches.first,
                          let date = dateParser.date(from: key) else { return nil }
                    let temperature = Double(period.temperature)
                    return Day(
                        date: date,
                        temperature: period.temperatureUnit == "C" ? temperature * 1.8 + 32 : temperature,
                        condition: Condition(summary: period.shortForecast)
                    )
                }
                guard !days.isEmpty else { throw URLError(.cannotParseResponse) }
                forecast = Forecast(days: days, source: .weatherService)
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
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

    private struct WeatherResponse: Decodable {
        let properties: Properties

        struct Properties: Decodable {
            let periods: [Period]
        }

        struct Period: Decodable {
            let startTime: String
            let isDaytime: Bool
            let temperature: Int
            let temperatureUnit: String
            let shortForecast: String
        }
    }
}
