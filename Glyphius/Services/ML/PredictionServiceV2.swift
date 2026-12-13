import Foundation

/// Pont entre l'ancien monde (PredictionService, RiskLevel à 5 cas utilisé par
/// InsightsView) et la nouvelle couche ML v2 (EnsemblePredictor multi-horizons).
///
/// ⚠️ AIDE INDICATIVE UNIQUEMENT — comme PredictionService, ne remplace jamais
/// une mesure réelle ni un avis médical.
///
/// Ce service NE supprime PAS PredictionService : il coexiste et peut le
/// remplacer progressivement. Il expose les mêmes concepts (prédiction +30 min,
/// RiskLevel) mais alimentés par l'ensemble ridge + MLP.
struct PredictionServiceV2 {

    private let forecasts: [GlucoseForecast]
    let isPersonalized: Bool
    let trainedOnCount: Int

    /// Construit le service à partir d'un ensemble de prévisions déjà calculées
    /// (typiquement obtenues via PersonalModelV2.shared.forecast(...)).
    init(forecasts: [GlucoseForecast], isPersonalized: Bool, trainedOnCount: Int) {
        self.forecasts = forecasts
        self.isPersonalized = isPersonalized
        self.trainedOnCount = trainedOnCount
    }

    /// La prévision à un horizon donné (30 min par défaut, pour compat InsightsView).
    func forecast(horizonMinutes: Int = 30) -> GlucoseForecast? {
        forecasts.first { $0.horizonMinutes == horizonMinutes }
    }

    /// Valeur prédite à +30 min (compat directe avec l'ancien `prediction: Double?`).
    var prediction30min: Double? {
        forecast(horizonMinutes: 30)?.predictedValue
    }

    /// Toutes les prévisions, pour un affichage multi-horizons.
    var allForecasts: [GlucoseForecast] { forecasts }

    /// Traduit la prévision +30 min vers le RiskLevel à 5 cas existant,
    /// pour rester compatible avec InsightsView sans rien casser.
    func riskLevel(current: GlucoseReading,
                   lowThreshold: Double,
                   highThreshold: Double) -> RiskLevel {
        guard let f = forecast(horizonMinutes: 30) else {
            // Repli : basé uniquement sur la valeur courante
            if current.value < lowThreshold { return .low }
            if current.value > highThreshold { return .high }
            return .stable
        }
        let predicted = f.predictedValue
        if current.value < lowThreshold || predicted < lowThreshold { return .low }
        if current.value > 250 || predicted > 250 { return .high }
        if f.hypoRisk == .high || predicted < lowThreshold + 10 { return .approachingLow }
        if f.hyperRisk == .high || predicted > highThreshold { return .approachingHigh }
        return .stable
    }
}
