import Foundation

/// Type d'insuline injectée.
enum InsulinType: String, Codable, CaseIterable, Identifiable, Sendable {
    case rapide
    case lente
    case mixte
    case autre

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rapide: return String(localized: "Rapide")
        case .lente:  return String(localized: "Lente")
        case .mixte:  return String(localized: "Mixte")
        case .autre:  return String(localized: "Autre")
        }
    }

    var icon: String {
        switch self {
        case .rapide: return "bolt.fill"
        case .lente:  return "clock.fill"
        case .mixte:  return "circle.lefthalf.filled"
        case .autre:  return "questionmark.circle.fill"
        }
    }
}

/// Une entrée du journal de traitement : injection d'insuline ou prise de glucides.
/// L'heure est libre : on peut antidater une entrée qu'on a oublié de saisir sur le moment.
struct TreatmentEntry: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case insulin
        case carbs
    }

    let id: UUID
    let kind: Kind
    let date: Date

    /// Dose en UI — renseignée si `kind == .insulin`.
    var insulinUnits: Double?
    var insulinType: InsulinType?

    /// Grammes de glucides — renseignés si `kind == .carbs`.
    var carbsGrams: Double?

    static func insulin(_ units: Double, type: InsulinType, at date: Date = .now) -> TreatmentEntry {
        TreatmentEntry(id: UUID(), kind: .insulin, date: date,
                       insulinUnits: units, insulinType: type, carbsGrams: nil)
    }

    static func carbs(_ grams: Double, at date: Date = .now) -> TreatmentEntry {
        TreatmentEntry(id: UUID(), kind: .carbs, date: date,
                       insulinUnits: nil, insulinType: nil, carbsGrams: grams)
    }
}
