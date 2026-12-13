import Foundation

/// Service d'intelligence locale Glyphius.
///
/// ⚠️ AIDE INDICATIVE UNIQUEMENT. Les prédictions et scores ci-dessous
/// ne remplacent JAMAIS une mesure réelle ni un avis médical. Toute
/// décision (resucrage, insuline) doit se baser sur la glycémie mesurée.
///
/// Le service utilise un modèle PERSONNEL (entraîné sur tes données) dès
/// qu'il est disponible, et retombe sur le modèle générique sinon.
struct PredictionService {

    /// Le modèle courant : personnel s'il existe, générique au départ.
    private let model: PersonalModel

    init(model: PersonalModel = PersonalModelStore.load()) {
        self.model = model
    }

    /// Indique si on utilise un modèle personnalisé.
    var isPersonalized: Bool {
        model.trainedOnCount > 0
    }

    /// Nombre de mesures ayant servi à l'entraînement personnel.
    var trainedOnCount: Int {
        model.trainedOnCount
    }

    // MARK: - Prédiction à +30 min

    /// Prédit la glycémie à +30 min à partir des dernières mesures.
    func predict(from readings: [GlucoseReading]) -> Double? {
        let values = readings.suffix(12).map { $0.value }
        guard values.count >= 5 else { return nil }
        let feats = Self.computeFeatures(Array(values))
        return model.predict(features: feats)
    }

    /// Calcule les 6 features attendues par le modèle.
    /// Doit rester synchronisé avec l'entraînement (Python + PersonalTrainer).
    static func computeFeatures(_ window: [Double]) -> [Double] {
        let n = window.count
        let last = window[n - 1]
        let slope = (window[n - 1] - window[0]) / Double(n)
        let recentSlope = (window[n - 1] - window[n - 3]) / 2
        let mean = window.reduce(0, +) / Double(n)
        let variance = window.reduce(0) { $0 + pow($1 - mean, 2) } / Double(n)
        let std = sqrt(variance)
        let accel = window[n - 1] - 2 * window[n - 3] + window[n - 5]
        return [last, slope, recentSlope, mean, std, accel]
    }

    // MARK: - Score de risque temps réel

    func riskScore(current: GlucoseReading, history: [GlucoseReading]) -> RiskLevel {
        let predicted = predict(from: history) ?? current.value
        if current.value < 70 || predicted < 70 { return .low }
        if current.value > 250 || predicted > 250 { return .high }
        if predicted < 80 { return .approachingLow }
        if predicted > 200 { return .approachingHigh }
        return .stable
    }
}

/// Niveau de risque glycémique à court terme.
enum RiskLevel {
    case low
    case approachingLow
    case stable
    case approachingHigh
    case high

    var label: String {
        switch self {
        case .low:             return String(localized: "Hypo — agis maintenant")
        case .approachingLow:  return String(localized: "Descente vers l'hypo")
        case .stable:          return String(localized: "Dans la cible")
        case .approachingHigh: return String(localized: "Montée vers l'hyper")
        case .high:            return String(localized: "Hyper — surveille")
        }
    }
}
