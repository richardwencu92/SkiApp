import FirebaseAuth
import ImageIO
import PhotosUI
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

struct ProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var googleAccount: GoogleAccount
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("profilePhoto") private var profilePhoto = Data()
    @AppStorage("profileSkiingLevel") private var skiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var snowboardingLevel: String?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showPhotoError = false

    @AppStorage("appLanguage") private var language = "en"

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    HStack(spacing: 16) {
                        profileAvatar
                        VStack(alignment: .leading, spacing: 8) {
                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                Text(profilePhoto.isEmpty ? "Add Profile Photo" : "Change Profile Photo")
                            }
                            .buttonStyle(.borderless)

                            if !profilePhoto.isEmpty {
                                Button("Remove Photo", role: .destructive) {
                                    selectedPhoto = nil
                                    profilePhoto = Data()
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }

                    TextField("Display Name", text: $displayName)
                        .textContentType(.name)

                    SportLevelPicker(title: "Skiing Level", selection: $skiingLevel)
                    SportLevelPicker(title: "Snowboarding Level", selection: $snowboardingLevel)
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
                        Text(verbatim: "한국어").tag("ko")
                        Text(verbatim: "Español").tag("es")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .peakPageBackground()
            .alert("Couldn’t Complete Google Sign-In", isPresented: $googleAccount.showError) {
                Button("OK", role: .cancel) {}
            }
            .alert("Couldn’t Load Profile Photo", isPresented: $showPhotoError) {
                Button("OK", role: .cancel) {}
            }
            .onAppear(perform: migrateProfileLevels)
            .task(id: selectedPhoto) {
                guard let selectedPhoto else { return }
                await loadPhoto(selectedPhoto)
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

    private var profileAvatar: some View {
        Group {
            if let photo = UIImage(data: profilePhoto) {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(PeakTheme.accent)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(Circle())
        .accessibilityLabel("Profile Photo")
    }

    private func loadPhoto(_ selection: PhotosPickerItem) async {
        do {
            guard let data = try await selection.loadTransferable(type: Data.self),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 320
                  ] as CFDictionary),
                  let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85) else {
                if !Task.isCancelled { showPhotoError = true }
                return
            }
            guard !Task.isCancelled, selectedPhoto == selection else { return }
            profilePhoto = jpeg
        } catch {
            if !Task.isCancelled { showPhotoError = true }
        }
    }

    private func migrateProfileLevels() {
        let defaults = UserDefaults.standard
        let previousLevel = defaults.string(forKey: "profileSkiLevel") ?? ""
        let previousStyle = defaults.string(forKey: "ridingStyle")

        if skiingLevel == nil {
            skiingLevel = previousStyle == "Snowboarder" ? "notApplicable" : previousLevel
        }
        if snowboardingLevel == nil {
            switch previousStyle {
            case "Skier": snowboardingLevel = "notApplicable"
            case "Snowboarder", "Both": snowboardingLevel = previousLevel
            default: snowboardingLevel = ""
            }
        }
    }
}

struct SportLevelPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String?

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Not set").tag(Optional(""))
            Text("Not applicable").tag(Optional("notApplicable"))
            ForEach(SkiLevel.allCases, id: \.self) { level in
                Text(LocalizedStringKey(level.title)).tag(Optional(level.rawValue))
            }
        }
    }
}
