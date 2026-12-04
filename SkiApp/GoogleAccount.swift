import Combine
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import SwiftUI
import UIKit

@MainActor
final class GoogleAccount: ObservableObject {
    @Published private(set) var user: User?
    @Published private(set) var isSigningIn = false
    @Published var showError = false
    @Published private(set) var customDisplayName = UserDefaults.standard.string(forKey: "displayName") ?? ""
    @Published private(set) var isDisplayNameReady = false

    var effectiveDisplayName: String {
        let custom = Self.cleanName(customDisplayName)
        return custom.isEmpty ? googleDisplayName : custom
    }

    private var googleDisplayName: String {
        Self.cleanName(user?.providerData.first { $0.providerID == "google.com" }?.displayName ?? "")
    }

    private static func cleanName(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    }

    let isConfigured: Bool
    private var authListener: AuthStateDidChangeListenerHandle?

    init() {
        let schemes = (Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? [])
            .flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let values = NSDictionary(contentsOfFile: path),
              let reversedClientID = values["REVERSED_CLIENT_ID"] as? String,
              schemes.contains(reversedClientID),
              let options = FirebaseOptions(contentsOfFile: path),
              let clientID = options.clientID else {
            isConfigured = false
            return
        }

        isConfigured = true
        if FirebaseApp.app() == nil {
            FirebaseApp.configure(options: options)
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in await self?.loadDisplayName(for: user) }
        }
    }

    private func loadDisplayName(for user: User?) async {
        self.user = user
        isDisplayNameReady = false
        guard let user else {
            customDisplayName = UserDefaults.standard.string(forKey: "displayName") ?? ""
            return
        }

        let defaults = UserDefaults.standard
        let existing = Self.cleanName(user.displayName ?? "")
        customDisplayName = existing == googleDisplayName ? "" : existing
        do {
            try await user.reload()
            guard self.user?.uid == user.uid else { return }
            let refreshed = Self.cleanName(user.displayName ?? "")
            customDisplayName = refreshed == googleDisplayName ? "" : refreshed
            if let legacy = defaults.string(forKey: "displayName"), !Self.cleanName(legacy).isEmpty,
               customDisplayName.isEmpty {
                try await setDisplayName(legacy)
            }
            defaults.removeObject(forKey: "displayName")
            isDisplayNameReady = true
        } catch {
            // Keep the cached profile available while offline. The next successful sign-in refreshes it.
        }
    }

    func setDisplayName(_ value: String) async throws {
        let name = Self.cleanName(value)
        if let user {
            let update = user.createProfileChangeRequest()
            update.displayName = name.isEmpty ? nil : name
            try await update.commitChanges()
            guard self.user?.uid == user.uid else { return }
            isDisplayNameReady = true
        } else {
            UserDefaults.standard.set(name, forKey: "displayName")
        }
        customDisplayName = name
    }

    func signIn() async {
        guard isConfigured, !isSigningIn else { return }
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var presenter = scene?.keyWindow?.rootViewController else {
            showError = true
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }

        isSigningIn = true
        defer { isSigningIn = false }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                showError = true
                return
            }
            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: result.user.accessToken.tokenString
            )
            try await Auth.auth().signIn(with: credential)
        } catch {
            let failure = error as NSError
            showError = failure.domain != kGIDSignInErrorDomain || failure.code != GIDSignInError.canceled.rawValue
        }
    }

    func signOut() {
        guard isConfigured else { return }
        do {
            try Auth.auth().signOut()
            GIDSignIn.sharedInstance.signOut()
        } catch {
            showError = true
        }
    }

    func handle(_ url: URL) {
        guard isConfigured else { return }
        GIDSignIn.sharedInstance.handle(url)
    }
}
