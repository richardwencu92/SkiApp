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

struct HomeProfileSummary: View {
    @EnvironmentObject private var account: GoogleAccount
    @AppStorage("profilePhoto") private var profilePhoto = Data()
    @AppStorage("profileSkiingLevel") private var skiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var snowboardingLevel: String?
    @State private var isShowingProfile = false

    var body: some View {
        Button {
            isShowingProfile = true
        } label: {
            HStack(spacing: 12) {
                ProfileAvatar(photoData: profilePhoto, size: 44)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Group {
                        if account.effectiveDisplayName.isEmpty {
                            Text("Profile")
                        } else {
                            Text(verbatim: account.effectiveDisplayName)
                        }
                    }
                    .font(PeakTheme.display(.headline))

                    if let skiingLevel, let level = SkiLevel(rawValue: skiingLevel) {
                        sport("Skier", icon: "figure.skiing.downhill", level: level)
                    }
                    if let snowboardingLevel, let level = SkiLevel(rawValue: snowboardingLevel) {
                        sport("Snowboarder", icon: "figure.snowboarding", level: level)
                    }
                }

                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isShowingProfile) {
            ProfileSettingsView()
        }
    }

    private func sport(_ title: LocalizedStringKey, icon: String, level: SkiLevel) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(title)
                SkiLevelSymbol(level: level, size: 20)
            }
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(PeakTheme.accent)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(LocalizedStringKey(level.title)))
    }
}

struct ProfileAvatar: View {
    let photoData: Data
    var size: CGFloat = 64
    var name: String? = nil
    var isSquare = false

    private var initials: String {
        (name ?? "").split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
    }

    var body: some View {
        Group {
            if let photo = UIImage(data: photoData) {
                Image(uiImage: photo).resizable().scaledToFill()
            } else if !initials.isEmpty {
                Text(verbatim: initials)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(PeakTheme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PeakTheme.highlight)
            } else {
                Image(systemName: isSquare ? "person.crop.square.fill" : "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(PeakTheme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: isSquare ? 0 : size / 2))
        .accessibilityLabel(name.map { Text(verbatim: $0) } ?? Text("Profile Photo"))
    }
}

struct ProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var googleAccount: GoogleAccount
    @State private var nameDraft = ""
    @State private var savingName = false
    @State private var showNameError = false
    @AppStorage("profilePhoto") private var profilePhoto = Data()
    @AppStorage("profilePhotoOwner") private var profilePhotoOwner = ""
    @AppStorage("profileSkiingLevel") private var skiingLevel: String?
    @AppStorage("profileSnowboardingLevel") private var snowboardingLevel: String?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showPhotoError = false

    @AppStorage("appLanguage") private var language = "en"
    @AppStorage(FirstRunTip.Topic.profile.storageKey) private var dismissedProfileTip = false

    var body: some View {
        NavigationStack {
            List {
                if !dismissedProfileTip {
                    FirstRunTip(.profile)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section("Profile") {
                    HStack(spacing: 16) {
                        ProfileAvatar(photoData: profilePhoto, isSquare: true)
                        VStack(alignment: .leading, spacing: 8) {
                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                Text(profilePhoto.isEmpty ? "Add Profile Photo" : "Change Profile Photo")
                            }
                            .buttonStyle(.borderless)

                            if !profilePhoto.isEmpty {
                                Button("Remove Photo", role: .destructive) {
                                    selectedPhoto = nil
                                    profilePhotoOwner = googleAccount.user?.uid ?? ""
                                    profilePhoto = Data()
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }

                    TextField("Display Name", text: $nameDraft)
                        .peakInputBox()
                        .textContentType(.name)

                    SportLevelPicker(title: "Skiing Level", selection: $skiingLevel)
                    SportLevelPicker(title: "Snowboarding Level", selection: $snowboardingLevel)
                }
                .peakPanelRow()
                .listSectionSeparator(.hidden)

                Section("Google Account") {
                    if let user = googleAccount.user {
                        if let email = user.email {
                            Text(email)
                                .textSelection(.enabled)
                        }
                        Button("Sign Out", role: .destructive) {
                            Task {
                                if await saveName() { googleAccount.signOut() }
                            }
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
                .peakPanelRow()
                .listSectionSeparator(.hidden)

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
                .peakPanelRow()
                .listSectionSeparator(.hidden)
            }
            .peakTripList()
            .alert("Couldn’t Complete Google Sign-In", isPresented: $googleAccount.showError) {
                Button("OK", role: .cancel) {}
            }
            .alert("Couldn’t Load Profile Photo", isPresented: $showPhotoError) {
                Button("OK", role: .cancel) {}
            }
            .alert("Couldn’t Save Display Name", isPresented: $showNameError) {
                Button("OK", role: .cancel) {}
            }
            .onAppear {
                nameDraft = googleAccount.customDisplayName
                migrateProfileLevels()
            }
            .onChange(of: googleAccount.customDisplayName) { previous, current in
                if nameDraft == previous { nameDraft = current }
            }
            .task(id: selectedPhoto) {
                guard let selectedPhoto else { return }
                await loadPhoto(selectedPhoto)
            }
            .navigationTitle("Profile & Language")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Task {
                            if await saveName() { dismiss() }
                        }
                    }
                    .disabled(savingName)
                }
            }
        }
        .environment(\.locale, Locale(identifier: language))
        .interactiveDismissDisabled(savingName || nameDraft != googleAccount.customDisplayName)
    }

    private func saveName() async -> Bool {
        guard !savingName else { return false }
        guard nameDraft != googleAccount.customDisplayName else { return true }
        savingName = true
        defer { savingName = false }
        do {
            try await googleAccount.setDisplayName(nameDraft)
            nameDraft = googleAccount.customDisplayName
            return true
        } catch {
            showNameError = true
            return false
        }
    }

    private func loadPhoto(_ selection: PhotosPickerItem) async {
        let owner = googleAccount.user?.uid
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
            guard !Task.isCancelled, selectedPhoto == selection, googleAccount.user?.uid == owner else { return }
            profilePhotoOwner = owner ?? ""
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
    @State private var showingOptions = false

    private var level: SkiLevel? { selection.flatMap(SkiLevel.init(rawValue:)) }

    private var emptyState: LocalizedStringKey {
        selection == "notApplicable" ? "Not applicable" : "Not set"
    }

    var body: some View {
        Button {
            showingOptions = true
        } label: {
            LabeledContent(title) {
                if let level {
                    SkiLevelSymbol(level: level, size: 22)
                } else {
                    Text(emptyState)
                }
            }
            .peakSelectionBox()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(level.map { Text(LocalizedStringKey($0.title)) } ?? Text(emptyState))
        .sheet(isPresented: $showingOptions) {
            NavigationStack {
                List {
                    Section {
                        HStack(spacing: 8) {
                            ForEach(SkiLevel.allCases, id: \.self) { choice in
                                Button {
                                    choose(choice.rawValue)
                                } label: {
                                    SkiLevelSymbol(level: choice)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(
                                            choice == level ? PeakTheme.accent.opacity(0.16) : Color.clear,
                                            in: Rectangle()
                                        )
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text(LocalizedStringKey(choice.title)))
                                .accessibilityAddTraits(choice == level ? .isSelected : [])
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    Section {
                        Button("Not set") { choose("") }
                        Button("Not applicable") { choose("notApplicable") }
                    }
                    .listRowBackground(Color.clear)
                }
                .peakTripList()
                .navigationTitle(Text(title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingOptions = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func choose(_ value: String) {
        selection = value
        showingOptions = false
    }
}
