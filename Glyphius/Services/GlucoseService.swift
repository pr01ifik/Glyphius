import Foundation

/// Couche d'accès aux données glycémiques.
///
/// Parle DIRECTEMENT au cloud Abbott via `LibreLinkClient` — il n'y a plus de
/// backend Node à lancer (`npm start`). L'interface publique (login, fetch…,
/// stream) reste inchangée pour les ViewModels.
struct GlucoseService {

    private let client = LibreLinkClient.shared

    // MARK: - Authentification

    /// Connexion au cloud Abbott avec les identifiants LibreLinkUp.
    func login(email: String, password: String) async throws {
        try await client.login(email: email, password: password)
    }

    /// Déconnexion (oublie la session en mémoire).
    func logout() async {
        await client.logout()
    }

    /// Indique si une session Abbott est active.
    func isLoggedIn() async -> Bool {
        await client.isAuthenticated
    }

    // MARK: - Données glycémiques

    /// Dernière mesure connue.
    func fetchCurrent() async throws -> GlucoseReading {
        guard let reading = try await client.fetchGraph().current else {
            throw GlucoseError.server(message: String(localized: "Aucune mesure disponible pour le moment."))
        }
        return reading
    }

    /// Historique complet : courbe /graph (~12 h) + logbook Abbott (~2 semaines).
    /// Le logbook est optionnel — s'il échoue, on garde au moins le graphe.
    /// Le tout alimente HistoryStore, donc l'entraînement de l'IA locale.
    func fetchHistory() async throws -> [GlucoseReading] {
        let graphHistory = try await client.fetchGraph().history
        let logbook = (try? await client.fetchLogbook()) ?? []

        // Fusion + dédoublonnage par timestamp, trié par date
        var seen = Set(graphHistory.map { $0.timestamp })
        var all = graphHistory
        for reading in logbook where !seen.contains(reading.timestamp) {
            seen.insert(reading.timestamp)
            all.append(reading)
        }
        return all.sorted { $0.date < $1.date }
    }

    /// Temps réel : Abbott ne pousse pas de flux, on interroge /graph périodiquement.
    /// LibreLinkUp se rafraîchit ~toutes les minutes → un sondage à 60 s suffit.
    func streamReadings() -> AsyncThrowingStream<GlucoseReading, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    while !Task.isCancelled {
                        if let reading = try await LibreLinkClient.shared
                            .fetchGraph(forceRefresh: true).current {
                            continuation.yield(reading)
                        }
                        try await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Erreurs réseau lisibles côté UI.
enum GlucoseError: LocalizedError {
    case network
    case invalidCredentials
    case notAuthenticated
    case server(message: String)

    var errorDescription: String? {
        switch self {
        case .network:            return String(localized: "Impossible de joindre le cloud Abbott.")
        case .invalidCredentials: return String(localized: "Email ou mot de passe LibreLinkUp incorrect.")
        case .notAuthenticated:   return String(localized: "Session expirée. Reconnecte-toi.")
        case .server(let msg):    return msg
        }
    }
}
