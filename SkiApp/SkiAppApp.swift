import SwiftUI

@main
struct SkiAppApp: App {
    @StateObject private var googleAccount = GoogleAccount()
    @AppStorage("appLanguage") private var language = "en"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.locale, Locale(identifier: language))
                .environmentObject(googleAccount)
                .tint(PeakTheme.accent)
                .onOpenURL(perform: googleAccount.handle)
        }
    }
}
