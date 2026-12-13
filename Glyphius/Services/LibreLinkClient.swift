import Foundation
import CryptoKit

/// Client natif du cloud Abbott « LibreLinkUp ».
///
/// Parle DIRECTEMENT à l'API Abbott depuis l'app — plus besoin d'un backend Node
/// (`npm start`). Réimplémente le protocole de `libre-link-unofficial-api` :
///   1. POST /llu/auth/login            → token + userId (+ redirection de région)
///   2. GET  /llu/connections           → patientId       (header Account-Id)
///   3. GET  /llu/connections/{id}/graph → mesure courante + historique
///
/// Singleton partagé : l'état d'authentification (token, patientId) est unique
/// pour toute l'app, comme l'était la session côté backend.
actor LibreLinkClient {
    static let shared = LibreLinkClient()
    private init() {}

    /// Version de l'app LibreLinkUp annoncée à Abbott.
    /// Les endpoints de données rejettent une version jugée trop ancienne
    /// (HTTP 403 / status 920). Si ça arrive, remonte ce numéro.
    private static let lluVersion = "4.16.0"

    /// URL par défaut (région US). Peut basculer via la redirection de région au login.
    private static let defaultApiUrl = "https://api-us.libreview.io"

    private var apiUrl = defaultApiUrl
    private var accessToken: String?
    private var accountId: String?   // SHA-256 hex de l'userId → header "Account-Id"
    private var patientId: String?

    /// Petit cache pour dédoublonner les appels /graph rapprochés (ex. fetchCurrent + fetchHistory en //).
    private var cachedGraph: (result: GraphResult, at: Date)?
    private let cacheTTL: TimeInterval = 5

    var isAuthenticated: Bool { accessToken != nil }

    struct GraphResult: Sendable {
        let current: GlucoseReading?
        let history: [GlucoseReading]
    }

    // MARK: - Authentification

    /// Connexion avec les identifiants LibreLinkUp (les mêmes que l'app mobile Abbott).
    func login(email: String, password: String) async throws {
        apiUrl = Self.defaultApiUrl
        accessToken = nil
        cachedGraph = nil
        try await performLogin(email: email, password: password, redirectsLeft: 2)
    }

    private func performLogin(email: String, password: String, redirectsLeft: Int) async throws {
        let body = try JSONEncoder().encode(["email": email, "password": password])
        let data = try await request(path: "llu/auth/login", method: "POST", body: body)
        let resp = try JSONDecoder().decode(LoginResponse.self, from: data)

        // Abbott peut demander de basculer sur le serveur régional de l'utilisateur.
        if resp.data?.redirect == true, let region = resp.data?.region {
            guard redirectsLeft > 0 else {
                throw GlucoseError.server(message: String(localized: "Redirection de région en boucle."))
            }
            apiUrl = try await findRegion(region)
            try await performLogin(email: email, password: password, redirectsLeft: redirectsLeft - 1)
            return
        }

        guard let token = resp.data?.authTicket?.token,
              let userId = resp.data?.user?.id else {
            throw GlucoseError.invalidCredentials
        }
        accessToken = token
        accountId = Self.sha256Hex(userId)
        patientId = nil
    }

    /// Résout l'URL régionale à partir du code région renvoyé par le login.
    private func findRegion(_ region: String) async throws -> String {
        let data = try await request(path: "llu/config/country?country=DE")
        let resp = try JSONDecoder().decode(CountryResponse.self, from: data)
        guard let api = resp.data?.regionalMap?[region]?.lslApi else {
            throw GlucoseError.server(message: String(localized: "Région Abbott introuvable (\(region))."))
        }
        return api
    }

    /// Oublie la session.
    func logout() {
        accessToken = nil
        accountId = nil
        patientId = nil
        cachedGraph = nil
    }

    // MARK: - Lecture des données

    /// Récupère la mesure courante + l'historique en un seul appel /graph.
    /// - Parameter forceRefresh: ignore le cache (utilisé par le polling temps réel).
    func fetchGraph(forceRefresh: Bool = false) async throws -> GraphResult {
        guard accessToken != nil else { throw GlucoseError.notAuthenticated }

        if !forceRefresh, let cached = cachedGraph,
           Date().timeIntervalSince(cached.at) < cacheTTL {
            return cached.result
        }

        let pid = try await ensurePatientId()
        let data = try await request(path: "llu/connections/\(pid)/graph",
                                     extraHeaders: accountIdHeader())
        let resp = try JSONDecoder().decode(GraphResponse.self, from: data)

        let conn = resp.data?.connection
        let targetHigh = conn?.targetHigh ?? 180
        let targetLow = conn?.targetLow ?? 70

        let current = (conn?.glucoseMeasurement ?? conn?.glucoseItem)
            .map { Self.makeReading($0, targetHigh: targetHigh, targetLow: targetLow) }
        let history = (resp.data?.graphData ?? [])
            .map { Self.makeReading($0, targetHigh: targetHigh, targetLow: targetLow) }

        let result = GraphResult(current: current, history: history)
        cachedGraph = (result, Date())
        return result
    }

    /// Récupère l'historique étendu du logbook Abbott (~2 semaines d'événements).
    /// Complète le /graph (limité à ~12 h) pour nourrir l'apprentissage de l'IA locale.
    func fetchLogbook() async throws -> [GlucoseReading] {
        guard accessToken != nil else { throw GlucoseError.notAuthenticated }
        let pid = try await ensurePatientId()
        let data = try await request(path: "llu/connections/\(pid)/logbook",
                                     extraHeaders: accountIdHeader())
        let resp = try JSONDecoder().decode(LogbookResponse.self, from: data)
        return (resp.data ?? []).map {
            Self.makeReading($0, targetHigh: 180, targetLow: 70)
        }
    }

    /// Récupère (et met en cache) le patientId de la première connexion LibreLinkUp.
    private func ensurePatientId() async throws -> String {
        if let patientId { return patientId }
        let data = try await request(path: "llu/connections", extraHeaders: accountIdHeader())
        let resp = try JSONDecoder().decode(ConnectionsResponse.self, from: data)
        guard let pid = resp.data?.first?.patientId else {
            throw GlucoseError.server(
                message: String(localized: "Aucune connexion trouvée. Vérifie qu'un capteur est partagé sur LibreLinkUp."))
        }
        patientId = pid
        return pid
    }

    // MARK: - Réseau

    private func accountIdHeader() -> [String: String] {
        guard let accountId else { return [:] }
        return ["Account-Id": accountId]
    }

    private func request(path: String,
                         method: String = "GET",
                         body: Data? = nil,
                         extraHeaders: [String: String] = [:]) async throws -> Data {
        guard let url = URL(string: "\(apiUrl)/\(path)") else { throw GlucoseError.network }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("llu.android", forHTTPHeaderField: "product")
        req.setValue(Self.lluVersion, forHTTPHeaderField: "version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("no-cache", forHTTPHeaderField: "cache-control")
        if let accessToken {
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraHeaders {
            req.setValue(value, forHTTPHeaderField: key)
        }
        req.httpBody = body

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw GlucoseError.network
        }

        guard let http = response as? HTTPURLResponse else { throw GlucoseError.network }
        if http.statusCode == 401 { throw GlucoseError.invalidCredentials }
        guard (200...299).contains(http.statusCode) else {
            throw GlucoseError.server(message: Self.describeError(status: http.statusCode, body: data))
        }
        return data
    }

    /// Construit un message lisible à partir du code HTTP et du corps d'erreur Abbott.
    /// Abbott encode souvent un `status` métier dans le corps (ex. 920 = app trop ancienne).
    private static func describeError(status httpStatus: Int, body: Data) -> String {
        let apiStatus = (try? JSONDecoder().decode(ErrorEnvelope.self, from: body))?.status
        if httpStatus == 403 || apiStatus == 920 || apiStatus == 911 {
            let suffix = apiStatus.map { ", status \($0)" } ?? ""
            return String(localized: "Abbott refuse la version de l'app (HTTP \(httpStatus)\(suffix)). Remonte `lluVersion` dans LibreLinkClient.swift.")
        }
        let suffix = apiStatus.map { " (status \($0))" } ?? ""
        return String(localized: "Abbott a répondu HTTP \(httpStatus)\(suffix).")
    }

    // MARK: - Conversion vers le modèle de l'app

    /// Index de flèche de tendance → libellé (aligné sur `GlucoseReading.trendSymbol`).
    private static let trendArrows = [
        "NotComputable", "SingleDown", "FortyFiveDown", "Flat", "FortyFiveUp", "SingleUp"
    ]

    private static func makeReading(_ m: LibreMeasurement,
                                    targetHigh: Double,
                                    targetLow: Double) -> GlucoseReading {
        let value = m.ValueInMgPerDl
        let trend: String? = m.TrendArrow.flatMap { idx in
            trendArrows.indices.contains(idx) ? trendArrows[idx] : nil
        }
        let date = parseTimestamp(m.Timestamp) ?? Date()
        return GlucoseReading(
            value: value,
            unit: "mg/dL",
            trend: trend,
            timestamp: isoFormatter.string(from: date),
            isHigh: targetHigh < value,
            isLow: targetLow > value
        )
    }

    /// Les timestamps Abbott arrivent au format US local, ex. "7/3/2026 8:53:00 PM".
    private static let apiDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d/yyyy h:mm:ss a"
        f.timeZone = TimeZone.current
        return f
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseTimestamp(_ raw: String) -> Date? {
        apiDateFormatter.date(from: raw)
    }

    private static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Modèles de réponse Abbott (décodage partiel)

private struct ErrorEnvelope: Decodable {
    let status: Int?
}

private struct LoginResponse: Decodable {
    let data: LoginData?
}
private struct LoginData: Decodable {
    let user: LibreUser?
    let authTicket: AuthTicket?
    let redirect: Bool?
    let region: String?
}
private struct LibreUser: Decodable { let id: String }
private struct AuthTicket: Decodable { let token: String }

private struct CountryResponse: Decodable { let data: CountryData? }
private struct CountryData: Decodable { let regionalMap: [String: Region]? }
private struct Region: Decodable { let lslApi: String }

private struct ConnectionsResponse: Decodable { let data: [LibreConnection]? }

private struct LogbookResponse: Decodable { let data: [LibreMeasurement]? }

private struct GraphResponse: Decodable { let data: GraphData? }
private struct GraphData: Decodable {
    let connection: LibreConnection?
    let graphData: [LibreMeasurement]?
}

private struct LibreConnection: Decodable {
    let patientId: String?
    let targetHigh: Double?
    let targetLow: Double?
    let glucoseMeasurement: LibreMeasurement?
    let glucoseItem: LibreMeasurement?
}

private struct LibreMeasurement: Decodable {
    let Timestamp: String
    let ValueInMgPerDl: Double
    let MeasurementColor: Int?
    let TrendArrow: Int?
}
