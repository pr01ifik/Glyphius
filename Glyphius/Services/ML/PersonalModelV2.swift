//
//  PersonalModelV2.swift
//  Glyphius — ML v2
//
//  Remplace PersonalModel. Orchestre l'entraînement de l'EnsemblePredictor
//  sur les données réelles accumulées par HistoryStore, entièrement en local.
//
//  Pipeline :
//    1. Lit les lectures depuis HistoryStore
//    2. Construit les échantillons (features à l'instant t → valeur à t + horizon)
//    3. Entraîne ridge + MLP pour chaque horizon, avec validation temporelle
//    4. Calcule les résidus de validation → intervalle de confiance
//    5. Persiste tout en JSON dans Application Support
//

import Foundation

actor PersonalModelV2 {

    static let shared = PersonalModelV2()

    private(set) var predictor = EnsemblePredictor()
    private(set) var lastTrainingDate: Date?
    private(set) var trainingSampleCount: Int = 0

    /// Nombre minimal d'échantillons pour lancer un entraînement.
    /// En dessous, le ridge seul peut tourner ; le MLP exige 40+ (voir GlucoseMLP.fit).
    static let minimumSamplesForRidge = 20
    static let minimumSamplesForMLP = 60

    private let persistenceURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glyphius", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // v4 : ajout de featureActive (neutralisation des features sans variance
        // d'entraînement) — un fichier plus ancien serait incompatible, on repart
        // d'un fichier neuf et le ré-entraînement se déclenche au prochain lancement.
        return dir.appendingPathComponent("personal_model_v4.json")
    }()

    private init() {
        Task { await load() }
    }

    // MARK: - Construction des échantillons

    /// Construit (X, y) pour un horizon donné à partir de lectures triées par date.
    /// Pour chaque instant t disposant d'au moins 60 min de lookback, on cherche
    /// la lecture la plus proche de t + horizon (tolérance ±6 min).
    /// Les traitements (insuline/glucides) sont fournis en entier : l'extracteur
    /// ne retient que ceux antérieurs à chaque ancre (pas de fuite du futur).
    ///
    /// Cible en RÉSIDU : y = valeur réelle − projection physiologique. Le ML
    /// apprend ainsi l'écart entre la théorie (réglages utilisateur) et la
    /// réponse réelle — à l'inférence on ré-ajoute la projection.
    private func buildSamples(readings: [GlucoseReading],
                              treatments: [TreatmentEntry],
                              physio: PhysioParams?,
                              horizonMinutes: Int)
        -> (X: [[Double]], y: [Double]) {
        var X: [[Double]] = []
        var y: [Double] = []

        let sorted = readings.sorted { $0.date < $1.date }
        guard sorted.count >= 10 else { return (X, y) }

        let lookbackSeconds: TimeInterval = 60 * 60
        let horizonSeconds = TimeInterval(horizonMinutes * 60)
        let tolerance: TimeInterval = 6 * 60

        for (i, anchor) in sorted.enumerated() {
            // Fenêtre de lookback
            let windowStart = anchor.date.addingTimeInterval(-lookbackSeconds)
            let window = sorted[0...i].filter { $0.date >= windowStart }
            guard window.count >= 4 else { continue }

            // Cible : lecture la plus proche de t + horizon
            let targetTime = anchor.date.addingTimeInterval(horizonSeconds)
            guard let target = sorted[(i + 1)...].min(by: {
                abs($0.date.timeIntervalSince(targetTime)) < abs($1.date.timeIntervalSince(targetTime))
            }), abs(target.date.timeIntervalSince(targetTime)) <= tolerance else { continue }

            guard let features = FeatureExtractor.extract(from: Array(window), treatments: treatments) else { continue }
            X.append(features)

            var residualTarget = target.value
            if let physio {
                residualTarget -= PhysioProjector.expectedDelta(
                    anchorBG: anchor.value,
                    anchorDate: anchor.date,
                    horizonMinutes: horizonMinutes,
                    treatments: treatments,
                    params: physio
                )
            }
            y.append(residualTarget)
        }

        return (X, y)
    }

    // MARK: - Entraînement

    /// Ré-entraîne tous les modèles sur l'historique complet. À appeler par exemple
    /// une fois par jour, ou après chaque grosse synchronisation d'historique.
    /// Retourne un résumé par horizon (RMSE ridge / MLP) pour affichage dans InsightsView.
    @discardableResult
    func retrain(with readings: [GlucoseReading],
                 treatments: [TreatmentEntry] = [],
                 physio: PhysioParams? = nil) async -> [TrainingSummary] {
        var summaries: [TrainingSummary] = []
        var newPredictor = EnsemblePredictor()

        for index in newPredictor.models.indices {
            let horizon = newPredictor.models[index].horizonMinutes
            let (X, y) = buildSamples(readings: readings, treatments: treatments,
                                      physio: physio, horizonMinutes: horizon)

            guard X.count >= Self.minimumSamplesForRidge else {
                summaries.append(TrainingSummary(horizonMinutes: horizon, sampleCount: X.count,
                                                 ridgeRMSE: nil, mlpRMSE: nil))
                continue
            }

            // Split temporel : 15% les plus récents en validation
            let valCount = max(Int(Double(X.count) * 0.15), 5)
            let trainCount = X.count - valCount
            let XTrain = Array(X[0..<trainCount]), yTrain = Array(y[0..<trainCount])
            let XVal = Array(X[trainCount...]), yVal = Array(y[trainCount...])

            // --- Ridge ---
            var ridgeRMSE: Double?
            if newPredictor.models[index].ridge.fit(X: XTrain, y: yTrain) {
                ridgeRMSE = Self.rmse(model: { newPredictor.models[index].ridge.predict($0) },
                                      X: XVal, y: yVal)
                newPredictor.models[index].ridgeValidationRMSE = ridgeRMSE ?? .infinity
            }

            // --- MLP (seulement si assez de données) ---
            var mlpRMSE: Double?
            if X.count >= Self.minimumSamplesForMLP {
                // Le MLP gère son propre split interne ; on lui donne tout
                mlpRMSE = newPredictor.models[index].mlp.fit(X: X, y: y)
                newPredictor.models[index].mlpValidationRMSE = mlpRMSE ?? .infinity
            }

            // --- Résidus de l'ensemble sur la validation → σ pour l'intervalle ---
            let residuals: [Double] = XVal.indices.compactMap { i in
                guard let pred = newPredictor.models[index].predict(features: XVal[i]) else { return nil }
                return pred - yVal[i]
            }
            if residuals.count >= 3 {
                let mean = residuals.reduce(0, +) / Double(residuals.count)
                let variance = residuals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +)
                    / Double(residuals.count - 1)
                newPredictor.models[index].residualStd = max(sqrt(variance), 3.0) // plancher 3 mg/dL
            }

            summaries.append(TrainingSummary(horizonMinutes: horizon, sampleCount: X.count,
                                             ridgeRMSE: ridgeRMSE, mlpRMSE: mlpRMSE))
        }

        predictor = newPredictor
        lastTrainingDate = Date()
        trainingSampleCount = summaries.map(\.sampleCount).max() ?? 0
        await save()
        return summaries
    }

    private static func rmse(model: ([Double]) -> Double?, X: [[Double]], y: [Double]) -> Double? {
        let errors: [Double] = X.indices.compactMap { i in
            guard let pred = model(X[i]) else { return nil }
            let e = pred - y[i]
            return e * e
        }
        guard !errors.isEmpty else { return nil }
        return sqrt(errors.reduce(0, +) / Double(errors.count))
    }

    // MARK: - Prédiction

    func forecast(readings: [GlucoseReading],
                  treatments: [TreatmentEntry] = [],
                  physio: PhysioParams? = nil,
                  lowThreshold: Double,
                  highThreshold: Double) -> [GlucoseForecast] {
        predictor.forecast(readings: readings,
                           treatments: treatments,
                           physio: physio,
                           lowThreshold: lowThreshold,
                           highThreshold: highThreshold)
    }

    // MARK: - Persistance

    private struct Persisted: Codable {
        let predictor: EnsemblePredictor
        let lastTrainingDate: Date?
        let trainingSampleCount: Int
    }

    private func save() async {
        let payload = Persisted(predictor: predictor,
                                lastTrainingDate: lastTrainingDate,
                                trainingSampleCount: trainingSampleCount)
        do {
            let data = try JSONEncoder().encode(payload)
            try data.write(to: persistenceURL, options: .atomic)
        } catch {
            print("PersonalModelV2: échec de sauvegarde — \(error)")
        }
    }

    private func load() async {
        guard let data = try? Data(contentsOf: persistenceURL),
              let payload = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        predictor = payload.predictor
        lastTrainingDate = payload.lastTrainingDate
        trainingSampleCount = payload.trainingSampleCount
    }
}

// MARK: - Résumé d'entraînement (pour InsightsView)

struct TrainingSummary: Codable, Sendable {
    let horizonMinutes: Int
    let sampleCount: Int
    let ridgeRMSE: Double?   // mg/dL, sur validation
    let mlpRMSE: Double?     // mg/dL, sur validation
}
