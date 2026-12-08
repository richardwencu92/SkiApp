import SwiftUI

@main
struct SkiAppApp: App {
    @StateObject private var googleAccount = GoogleAccount()
    @AppStorage("appLanguage") private var language = "en"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .doneOnSubmit()
                .environment(\.locale, Locale(identifier: language))
                .environmentObject(googleAccount)
                .tint(PeakTheme.action)
                .preferredColorScheme(.light)
        }
    }
}
