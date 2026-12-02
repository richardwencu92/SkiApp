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
            Task { @MainActor in self?.user = user }
        }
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
