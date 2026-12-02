import SwiftUI

struct BreckenridgeSnowView: View {
    @State private var forecast: Forecast?
    @State private var unavailable = false

    var body: some View {
        Section {
            if let forecast {
                ForEach(Array(forecast.daily.time.indices), id: \.self) { index in
                    let date = forecast.daily.time[index]
                    LabeledContent {
                        if let centimeters = forecast.daily.snowfallSum[index] {
                            Text((centimeters / 2.54).formatted(.number.precision(.fractionLength(1))) + " in")
                        } else {
                            Text("Unavailable")
                        }
                    } label: {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    }
                }
            } else if unavailable {
                Text("Live snowfall forecast is temporarily unavailable.")
                    .foregroundStyle(.secondary)
                Button("Retry Forecast", systemImage: "arrow.clockwise") {
                    Task { await load() }
                }
            } else {
                ProgressView("Loading forecast")
            }

            Link(destination: Self.reportURL) {
                Label("Official Breckenridge Snow Report", systemImage: "arrow.up.right.square")
            }
        } header: {
            Text("Breckenridge Snow Forecast")
        } footer: {
            Link("Modeled snowfall forecast by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
        }
        .task { await load() }
    }

    private static let reportURL = URL(string: "https://www.breckenridge.com/the-mountain/mountain-conditions/snow-and-weather-report.aspx")!
    private static let forecastURL = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=39.48&longitude=-106.08&elevation=3360&daily=snowfall_sum&timezone=America%2FDenver&forecast_days=3")!

    private func load() async {
        unavailable = false
        do {
            let request = URLRequest(url: Self.forecastURL, timeoutInterval: 12)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }

            let skiDate = DateFormatter()
            skiDate.locale = Locale(identifier: "en_US_POSIX")
            skiDate.timeZone = .current
            skiDate.dateFormat = "yyyy-MM-dd"

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .formatted(skiDate)
            let forecast = try decoder.decode(Forecast.self, from: data)
            guard !forecast.daily.time.isEmpty, forecast.daily.time.count == forecast.daily.snowfallSum.count else {
                throw URLError(.cannotParseResponse)
            }
            self.forecast = forecast
        } catch {
            if !Task.isCancelled {
                unavailable = true
            }
        }
    }

    private struct Forecast: Decodable {
        let daily: Daily

        struct Daily: Decodable {
            let time: [Date]
            let snowfallSum: [Double?]

            enum CodingKeys: String, CodingKey {
                case time
                case snowfallSum = "snowfall_sum"
            }
        }
    }
}
