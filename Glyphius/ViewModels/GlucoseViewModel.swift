import Foundation
import SwiftUI
import Combine

/// ViewModel principal — glycémie + IA locale + apprentissage personnel.
@MainActor
final class GlucoseViewModel: ObservableObject {
    @Published var current: GlucoseReading?
    @Published var history: [GlucoseReading] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    // Journal de traitement (insuline + glucides) — partagé entre les onglets,
    // affiché sur le graphe et injecté comme features dans le ML v2.
    @Published var treatments: [TreatmentEntry] = []

    // Sorties de l'IA locale (ancien modèle)
    @Published var prediction: Double?
    @Published var risk: RiskLevel = .stable
    @Published var patterns: [PatternDetector.Pattern] = []

    // État du modèle personnel (ancien)
    @Published var isPersonalized = false
    @Published var modelTrainedOn = 0
    @Published var daysCovered = 0

    // ML v2: ensemble ridge + MLP multi-horizons (nouveau)
    @Published var forecasts: [GlucoseForecast] = []
    @Published var trainingSummaries: [TrainingSummary] = []
    @Published var isTrainingV2 = false

    // Facteurs de correction appris sur tes corrections réelles (CorrectionLearner)
    @Published var correctionEstimates: [CorrectionEstimate] = []

    private let service: GlucoseService
    private var predictor = PredictionService()
    private let patternDetector = PatternDetector()
    private let trainer = PersonalTrainer()
    private var streamTask: Task<Void, Never>?

    init(service: GlucoseService = GlucoseService()) {
        self.service = service
    }

    /// Charge les données, accumule l'historique, lance l'IA et l'apprentissage.
    func load() async {
        isLoading = true
        errorMessage = nil

        // Le journal se charge toujours, même si le réseau échoue ensuite
        treatments = await TreatmentStore.shared.load()

        do {
            async let currentReq = service.fetchCurrent()
            async let historyReq = service.fetchHistory()
            self.current = try await currentReq
            let fetched = try await historyReq

            // Accumulation persistante (apprentissage long terme)
            await HistoryStore.shared.merge(fetched)
            let stored = await HistoryStore.shared.load()

            // Affiche le plus complet des deux : le store accumulé, ou à défaut le fetch direct
            self.history = stored.count >= fetched.count ? stored : fetched

            runIntelligence()
            await retrainIfNeeded()
            
            // ML v2 : entraîner si assez de temps a passé depuis le dernier entraînement
            let lastTrain = await PersonalModelV2.shared.lastTrainingDate ?? .distantPast
            let timeSinceLastTrain = Date().timeIntervalSince(lastTrain)
            if timeSinceLastTrain > 3600 {  // n'entraîne que si >1h depuis le dernier
                await retrainV2()
            }
            
            // ML v2 : rafraîchir les prévisions
            await refreshForecastsV2()

            // Calibration des facteurs de correction sur les données réelles
            await updateCorrectionLearning()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Calibration des facteurs de correction par l'IA

    /// Analyse les corrections pures du journal, publie les estimations et —
    /// si l'ajustement auto est activé — met à jour les réglages en douceur
    /// (lissage 50/50 pour éviter les sauts sur une estimation encore fragile).
    func updateCorrectionLearning() async {
        let readings = await HistoryStore.shared.load()
        let allTreatments = await TreatmentStore.shared.load()

        let estimates = await Task.detached(priority: .utility) {
            CorrectionLearner.estimate(readings: readings, treatments: allTreatments)
        }.value

        correctionEstimates = estimates

        let settings = Settings.shared
        guard settings.autoTuneCorrections else { return }
        for estimate in estimates {
            let old = settings.correctionFactor(forTier: estimate.tier)
            let blended = old + 0.5 * (estimate.unitsPer30 - old)
            settings.setCorrectionFactor((blended * 10).rounded() / 10, forTier: estimate.tier)
        }
    }

    /// Stream temps réel : chaque mesure est accumulée + relance l'IA.
    func startStreaming() {
        streamTask?.cancel()
        streamTask = Task {
            do {
                for try await reading in service.streamReadings() {
                    self.current = reading
                    await HistoryStore.shared.merge([reading])
                    self.history = await HistoryStore.shared.load()
                    runIntelligence()
                    
                    // ML v2 : rafraîchir les prévisions à chaque nouvelle lecture
                    // (pas d'entraînement, c'est trop cher pour chaque lecture)
                    await refreshForecastsV2()
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
    }

    // MARK: - Journal de traitement (insuline + glucides)

    /// Ajoute une entrée au journal et met à jour immédiatement les prévisions :
    /// un repas ou une injection change la trajectoire attendue de la glycémie.
    func addTreatment(_ entry: TreatmentEntry) async {
        treatments = await TreatmentStore.shared.add(entry)
        await refreshForecastsV2()
    }

    /// Supprime une entrée et recalcule les prévisions.
    func deleteTreatment(id: UUID) async {
        treatments = await TreatmentStore.shared.delete(id: id)
        await refreshForecastsV2()
    }

    // MARK: - IA locale (ancien modèle)

    private func runIntelligence() {
        prediction = predictor.predict(from: history)
        if let current {
            risk = predictor.riskScore(current: current, history: history)
        }
        patterns = patternDetector.analyze(history)
        isPersonalized = predictor.isPersonalized
        modelTrainedOn = predictor.trainedOnCount
    }

    // MARK: - Apprentissage personnel (ancien modèle)

    /// Ré-entraîne le modèle sur les données accumulées, si possible.
    /// S'exécute en arrière-plan pour ne pas bloquer l'UI.
    private func retrainIfNeeded() async {
        let allHistory = await HistoryStore.shared.load()
        daysCovered = await HistoryStore.shared.daysCovered()

        // Entraînement hors du main thread (calcul matriciel)
        let trainer = self.trainer
        let newModel = await Task.detached(priority: .utility) {
            trainer.train(on: allHistory)
        }.value

        guard let newModel else { return }

        // Sauvegarde et recharge le prédicteur avec le modèle personnel
        PersonalModelStore.save(newModel)
        predictor = PredictionService(model: newModel)
        runIntelligence()
    }

    // MARK: - ML v2: Ensemble Ridge + MLP pour prédictions multi-horizons

    /// Re-entraîne tous les modèles (ridge + MLP) sur l'historique complet.
    /// À appeler après une synchronisation majeure d'historique.
    func retrainV2() async {
        isTrainingV2 = true
        defer { isTrainingV2 = false }

        let readings = await HistoryStore.shared.load()
        guard !readings.isEmpty else {
            print("[ML v2] Pas assez de données pour entraîner")
            return
        }

        // Le journal complet part à l'entraînement : le modèle apprend l'effet
        // réel de TES doses et de TES repas sur ta glycémie (résidu vs théorie).
        let allTreatments = await TreatmentStore.shared.load()
        let physio = PhysioParams.current()
        let summaries = await PersonalModelV2.shared.retrain(
            with: readings, treatments: allTreatments, physio: physio)
        self.trainingSummaries = summaries

        print("[ML v2] Entraînement terminé")
        for s in summaries {
            let ridgeStr = s.ridgeRMSE.map { String(format: "%.1f", $0) } ?? "—"
            let mlpStr = s.mlpRMSE.map { String(format: "%.1f", $0) } ?? "—"
            print("[ML v2]   +\(s.horizonMinutes)min: \(s.sampleCount) samples, ridge=\(ridgeStr)mg/dL, mlp=\(mlpStr)mg/dL")
        }
    }

    /// Met à jour les prévisions pour les 3 horizons (15/30/60 min).
    /// À appeler après chaque nouvelle lecture ou après un entraînement.
    func refreshForecastsV2() async {
        let readings = await HistoryStore.shared.load()
        let settings = Settings.shared
        self.forecasts = await PersonalModelV2.shared.forecast(
            readings: readings,
            treatments: treatments,
            physio: PhysioParams.current(),
            lowThreshold: settings.low,
            highThreshold: settings.high
        )
    }
}
