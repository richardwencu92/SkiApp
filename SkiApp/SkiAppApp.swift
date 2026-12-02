import SwiftUI

@main
struct SkiAppApp: App {
    @AppStorage("appLanguage") private var language = "en"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.locale, Locale(identifier: language))
        }
    }
}
