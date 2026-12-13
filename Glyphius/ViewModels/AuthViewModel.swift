import Foundation
import SwiftUI
import Combine

/// Pilote l'état de connexion de l'app.
/// Gère le login, le stockage Keychain, et la reconnexion auto au démarrage.
@MainActor
final class AuthViewModel: ObservableObject {
    enum State {
        case loggedOut
        case authenticating
        case loggedIn
    }

    @Published var state: State = .loggedOut
    @Published var errorMessage: String?

    private let service: GlucoseService

    init(service: GlucoseService = GlucoseService()) {
        self.service = service
    }

    /// Tente une reconnexion silencieuse avec les identifiants du Keychain.
    /// Appelé au lancement de l'app.
    func tryAutoLogin() async {
        guard let creds = KeychainStore.load() else {
            state = .loggedOut
            return
        }
        state = .authenticating
        do {
            try await service.login(email: creds.email, password: creds.password)
            state = .loggedIn
        } catch {
            // Identifiants périmés ou serveur indisponible → retour au login
            state = .loggedOut
        }
    }

    /// Login déclenché par l'utilisateur depuis l'écran de connexion.
    func login(email: String, password: String) async {
        errorMessage = nil
        state = .authenticating
        do {
            try await service.login(email: email, password: password)
            KeychainStore.save(email: email, password: password)
            state = .loggedIn
        } catch {
            errorMessage = error.localizedDescription
            state = .loggedOut
        }
    }

    /// Déconnexion : efface le Keychain et la session Abbott.
    func logout() async {
        await service.logout()
        KeychainStore.delete()
        state = .loggedOut
    }
}
