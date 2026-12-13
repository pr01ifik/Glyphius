//
//  PhysioProjector.swift
//  Glyphius — ML v2
//
//  Couche physiologique du prédicteur hybride.
//
//  Problème résolu : un modèle purement statistique ne peut réagir à une
//  injection ou un repas que s'il a vu des mois de journal — au début, ces
//  features ont un poids nul et la prévision ne bouge pas quand on saisit.
//
//  Solution (même principe que les boucles hybrides commerciales) :
//    prévision = ML(features) + projection physiologique
//  La projection utilise les réglages de l'utilisateur (facteurs de correction
//  par palier + ratio glucides) → réponse immédiate à chaque saisie.
//  Le ML est entraîné sur le RÉSIDU (réalité − projection) : il apprend donc
//  l'écart entre la théorie et la réponse réelle de l'utilisateur, et la
//  précision s'améliore à mesure que le journal se remplit.
//

import Foundation

/// Instantané Sendable des paramètres physiologiques (réglages utilisateur).
/// Nécessaire car Settings vit sur le MainActor alors que l'entraînement
/// tourne dans l'actor PersonalModelV2.
struct PhysioParams: Codable, Sendable {
    /// UI de rapide pour faire baisser la glycémie de 30 mg/dL, par palier.
    var factorAt180: Double
    var factorAt250: Double
    var factorAt300: Double
    var factorAt350: Double
    var factorAt400: Double
    /// UI d'insuline rapide par gramme de glucides.
    var unitsPerGramCarb: Double

    @MainActor
    static func current() -> PhysioParams {
        let s = Settings.shared
        return PhysioParams(
            factorAt180: s.correctionAt180,
            factorAt250: s.correctionAt250,
            factorAt300: s.correctionAt300,
            factorAt350: s.correctionAt350,
            factorAt400: s.correctionAt400,
            unitsPerGramCarb: s.unitsPerGramCarb
        )
    }

    /// Sensibilité : mg/dL de baisse par UI de rapide, au niveau de glycémie donné.
    /// 0 si le facteur du palier n'est pas renseigné (pas de projection insuline).
    func isf(at bg: Double) -> Double {
        let factor: Double
        switch bg {
        case ..<250: factor = factorAt180
        case ..<300: factor = factorAt250
        case ..<350: factor = factorAt300
        case ..<400: factor = factorAt350
        default:     factor = factorAt400
        }
        guard factor > 0 else { return 0 }
        return 30 / factor
    }
}

/// Projection physiologique : de combien la glycémie devrait bouger sur
/// [t, t + horizon] du seul fait de l'insuline active et des glucides en digestion.
enum PhysioProjector {

    /// Fraction absorbée d'une dose ou d'un repas d'âge donné (modèle linéaire).
    private static func absorbedFraction(age: TimeInterval, duration: TimeInterval) -> Double {
        min(max(age / duration, 0), 1)
    }

    /// Delta de glycémie attendu (mg/dL, signé) sur [anchorDate, anchorDate + horizon].
    /// Seules les entrées antérieures à l'ancre comptent — à l'inférence on ne
    /// connaît pas les doses futures, l'entraînement doit voir la même chose.
    static func expectedDelta(anchorBG: Double,
                              anchorDate: Date,
                              horizonMinutes: Int,
                              treatments: [TreatmentEntry],
                              params: PhysioParams) -> Double {
        let horizon = TimeInterval(horizonMinutes * 60)
        let isf = params.isf(at: anchorBG)
        let risePerGram = params.unitsPerGramCarb * isf

        var delta = 0.0
        for t in treatments where t.date <= anchorDate {
            let ageNow = anchorDate.timeIntervalSince(t.date)
            let ageEnd = ageNow + horizon

            switch t.kind {
            case .insulin:
                guard let units = t.insulinUnits, isf > 0 else { continue }
                // Seule la rapide (et la moitié rapide d'une mixte) agit à ces
                // horizons courts ; la lente est un fond continu déjà reflété
                // dans la dynamique de la courbe.
                let rapidUnits: Double
                switch t.insulinType {
                case .rapide: rapidUnits = units
                case .mixte:  rapidUnits = units * 0.5
                default:      continue
                }
                let used = absorbedFraction(age: ageEnd, duration: FeatureExtractor.rapidInsulinDuration)
                         - absorbedFraction(age: ageNow, duration: FeatureExtractor.rapidInsulinDuration)
                delta -= rapidUnits * used * isf

            case .carbs:
                guard let grams = t.carbsGrams else { continue }
                let used = absorbedFraction(age: ageEnd, duration: FeatureExtractor.carbAbsorptionDuration)
                         - absorbedFraction(age: ageNow, duration: FeatureExtractor.carbAbsorptionDuration)
                delta += grams * used * risePerGram
            }
        }
        return delta
    }
}
