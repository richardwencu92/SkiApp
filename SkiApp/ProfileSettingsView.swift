import SwiftUI

struct ProfileButton: View {
    @State private var isShowingProfile = false

    var body: some View {
        Button("Profile", systemImage: "person.crop.circle") {
            isShowingProfile = true
        }
        .labelStyle(.iconOnly)
        .sheet(isPresented: $isShowingProfile) {
            ProfileSettingsView()
        }
    }
}

private struct ProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("appLanguage") private var language = "en"

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Display Name", text: $displayName)
                        .textContentType(.name)
                }

                Section("Language") {
                    Picker("App Language", selection: $language) {
                        Text(verbatim: "English").tag("en")
                        Text(verbatim: "简体中文").tag("zh-Hans")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .navigationTitle("Profile & Language")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .environment(\.locale, Locale(identifier: language))
    }
}
