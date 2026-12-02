import FirebaseAuth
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
    @EnvironmentObject private var googleAccount: GoogleAccount
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("appLanguage") private var language = "en"

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Display Name", text: $displayName)
                        .textContentType(.name)
                }

                Section("Google Account") {
                    if let user = googleAccount.user {
                        if let email = user.email {
                            Text(email)
                                .textSelection(.enabled)
                        }
                        Button("Sign Out", role: .destructive) {
                            googleAccount.signOut()
                        }
                    } else {
                        Button("Sign in with Google") {
                            Task { await googleAccount.signIn() }
                        }
                        .disabled(!googleAccount.isConfigured || googleAccount.isSigningIn)

                        if !googleAccount.isConfigured {
                            Text("Google sign-in setup is incomplete.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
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
            .alert("Couldn’t Complete Google Sign-In", isPresented: $googleAccount.showError) {
                Button("OK", role: .cancel) {}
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
