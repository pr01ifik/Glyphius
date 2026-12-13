//
//  EnsemblePredictor.swift
//  Glyphius — ML v2
//
//  Combine RidgeRegressor + GlucoseMLP par horizon de prédiction (15/30/60 min).
//  Pondération de l'ensemble par l'inverse de l'erreur de validation de chaque modèle.
//  Fournit un intervalle de confiance à 80% et une estimation du risque d'hypo/hyper.
//

import Foundation

// MARK: - Résultat de prédiction

struct GlucoseForecast: Codable, Sendable {
    let horizonMinutes: Int
    let predictedValue: Double
    let lowerBound: Double     // borne basse de l'intervalle à 80%
    let upperBound: Double     // borne haute
    let hypoRisk: ForecastRisk    // risque de passer sous le seuil bas
    let hyperRisk: ForecastRisk   // risque de passer au-dessus du seuil haut

    enum ForecastRisk: String, Codable, Sendable {
        case low, moderate, high
    }
}

// MARK: - Modèle par horizon

struct HorizonModel: Codable, Sendable {
    let horizonMinutes: Int
    var ridge = RidgeRegressor()
    var mlp = GlucoseMLP()

    // Erreurs de validation (RMSE, mg/dL) — servent à pondérer l'ensemble
    var ridgeValidationRMSE: Double = .infinity
    var mlpValidationRMSE: Double = .infinity

    // Écart-type des résidus de l'ensemble sur validation → intervalle de confiance
    var residualStd: Double = 20.0 // valeur par défaut prudente

    var isTrained: Bool { ridge.isTrained || mlp.isTrained }

    /// Poids de l'ensemble : inverse de la RMSE de validation, normalisé.
    /// Un modèle non entraîné ou très mauvais pèse ~0.
    var ensembleWeights: (ridge: Double, mlp: Double) {
        let rScore = ridge.isTrained && ridgeValidationRMSE.isFinite ? 1.0 / max(ridgeValidationRMSE, 1e-6) : 0
        let mScore = mlp.isTrained && mlpValidationRMSE.isFinite ? 1.0 / max(mlpValidationRMSE, 1e-6) : 0
        let total = rScore + mScore
        guard total > 0 else { return (0.5, 0.5) }
        return (rScore / total, mScore / total)
    }

    func predict(features: [Double]) -> Double? {
        let (wR, wM) = ensembleWeights
        let ridgePred = ridge.predict(features)
        let mlpPred = mlp.predict(features)

        switch (ridgePred, mlpPred) {
        case let (.some(r), .some(m)): return wR * r + wM * m
        case let (.some(r), nil):      return r
        case let (nil, .some(m)):      return m
        default:                       return nil
        }
    }
}

// MARK: - Prédicteur d'ensemble

struct EnsemblePredictor: Codable, Sendable {

    static let horizons = [15, 30, 60] // minutes

    var models: [HorizonModel] = horizons.map { HorizonModel(horizonMinutes: $0) }

    var isTrained: Bool { models.contains { $0.isTrained } }

    /// z-score pour un intervalle de confiance à 80% (±1.28σ)
    private static let z80 = 1.28

    /// Prédit la glycémie à tous les horizons entraînés.
    /// - Parameters:
    ///   - readings: fenêtre récente de lectures (≥ 60 min recommandé)
    ///   - treatments: journal insuline/glucides — l'insuline active et les glucides
    ///     en cours d'absorption modulent directement la prédiction
    ///   - lowThreshold / highThreshold: seuils utilisateur (depuis SettingsView / @AppStorage)
    func forecast(readings: [GlucoseReading],
                  treatments: [TreatmentEntry] = [],
                  physio: PhysioParams? = nil,
                  lowThreshold: Double,
                  highThreshold: Double) -> [GlucoseForecast] {
        guard let features = FeatureExtractor.extract(from: readings, treatments: treatments) else { return [] }

        return models.compactMap { model in
            guard model.isTrained, let base = model.predict(features: features) else { return nil }

            // Hybride : ML (résidu appris) + projection physiologique immédiate.
            // C'est la projection qui fait bouger la prévision dès qu'un repas
            // ou une injection est saisi, sans attendre un ré-entraînement.
            var predicted = base
            if let physio, let last = readings.last {
                predicted += PhysioProjector.expectedDelta(
                    anchorBG: last.value,
                    anchorDate: last.date,
                    horizonMinutes: model.horizonMinutes,
                    treatments: treatments,
                    params: physio
                )
            }

            // Garde-fou physiologique : la glycémie ne varie pas de plus de
            // ~4 mg/dL par minute. Une prédiction au-delà est forcément une
            // erreur du modèle, pas une réalité — on la ramène dans le plausible.
            if let current = readings.last?.value {
                let maxSwing = 4.0 * Double(model.horizonMinutes)
                predicted = min(max(predicted, current - maxSwing), current + maxSwing)
            }
            predicted = min(max(predicted, 20), 500) // bornes absolues

            let sigma = model.residualStd
            let lower = predicted - Self.z80 * sigma
            let upper = predicted + Self.z80 * sigma

            // Risque : à quelle distance (en σ) le seuil se trouve-t-il de la prédiction ?
            func risk(distanceInSigma: Double) -> GlucoseForecast.ForecastRisk {
                if distanceInSigma < 0.5 { return .high }      // seuil à moins de 0.5σ
                if distanceInSigma < 1.5 { return .moderate }
                return .low
            }
            let hypoDist = (predicted - lowThreshold) / max(sigma, 1e-6)
            let hyperDist = (highThreshold - predicted) / max(sigma, 1e-6)

            return GlucoseForecast(
                horizonMinutes: model.horizonMinutes,
                predictedValue: predicted,
                lowerBound: max(lower, 20),  // borne physiologique
                upperBound: min(upper, 500),
                hypoRisk: risk(distanceInSigma: hypoDist),
                hyperRisk: risk(distanceInSigma: hyperDist)
            )
        }
    }
}
