import Foundation

/// Une lecture glycémique, telle que fournie par le client Abbott (LibreLinkClient).
struct GlucoseReading: Codable, Identifiable, Equatable, Sendable {
    var id: String { timestamp }   // le timestamp sert d'identifiant unique

    let value: Double
    let unit: String
    let trend: String?
    let timestamp: String
    let isHigh: Bool
    let isLow: Bool

    enum CodingKeys: String, CodingKey {
        case value, unit, trend, timestamp, isHigh, isLow
    }
}

// MARK: - Confort d'affichage

extension GlucoseReading {
    /// Formatter ISO 8601 qui gère les millisecondes (ex: 2026-06-18T13:05:55.000Z).
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Formatter de secours sans millisecondes.
    private static let isoFormatterNoMillis: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Date parsée depuis le timestamp ISO 8601 (avec ou sans millisecondes).
    var date: Date {
        Self.isoFormatter.date(from: timestamp)
            ?? Self.isoFormatterNoMillis.date(from: timestamp)
            ?? Date()
    }

    /// Symbole flèche pour la tendance.
    var trendSymbol: String {
        switch trend {
        case "SingleUp", "Rising":          return "↑"
        case "FortyFiveUp":                 return "↗"
        case "Flat", "Stable":              return "→"
        case "FortyFiveDown":               return "↘"
        case "SingleDown", "Falling":       return "↓"
        default:                            return "–"
        }
    }

    /// Couleur sémantique selon la valeur.
    var status: GlucoseStatus {
        if isLow || value < 70 { return .low }
        if isHigh || value > 180 { return .high }
        return .normal
    }
}

enum GlucoseStatus {
    case low, normal, high
}
