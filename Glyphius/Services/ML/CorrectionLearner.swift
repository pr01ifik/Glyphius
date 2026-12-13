//
//  CorrectionLearner.swift
//  Glyphius — ML v2
//
//  Apprend les VRAIS facteurs de correction de l'utilisateur à partir de ses
//  données : pour chaque correction « pure » (insuline rapide, sans repas ni
//  autre dose autour), on mesure la baisse réelle de glycémie sur la durée
//  d'action et on en déduit les UI nécessaires pour −30 mg/dL, par palier.
//
//  Les estimations alimentent les réglages (ajustement auto, débrayable) —
//  la saisie manuelle reste toujours possible.
//

import Foundation

/// Estimation apprise pour un palier de glycémie.
struct CorrectionEstimate: Codable, Sendable, Identifiable {
    /// Palier : 180, 250, 300, 350 ou 400 (mg/dL).
    let tier: Int
    /// UI de rapide pour faire baisser de 30 mg/dL, estimées sur tes données.
    let unitsPer30: Double
    /// Nombre de corrections pures observées pour ce palier.
    let eventCount: Int

    var id: Int { tier }
}

enum CorrectionLearner {

    /// Horizon de mesure : à 3 h 30, ~87,5 % de la rapide a agi (modèle linéaire 4 h).
    private static let measureDelay: TimeInterval = 3.5 * 3600
    private static let measureTolerance: TimeInterval = 30 * 60
    /// Événements minimum par palier pour publier une estimation.
    static let minimumEvents = 3

    /// Palier de glycémie (mêmes bornes que BolusAdvisor / PhysioParams).
    static func tier(for bg: Double) -> Int {
        switch bg {
        case ..<250: return 180
        case ..<300: return 250
        case ..<350: return 300
        case ..<400: return 350
        default:     return 400
        }
    }

    /// Analyse l'historique et le journal, retourne une estimation par palier
    /// ayant au moins `minimumEvents` corrections pures observées.
    static func estimate(readings: [GlucoseReading],
                         treatments: [TreatmentEntry]) -> [CorrectionEstimate] {
        let sorted = readings.sorted { $0.date < $1.date }
        guard sorted.count > 10 else { return [] }

        /// Lecture la plus proche d'un instant, dans une tolérance donnée.
        func reading(near target: Date, tolerance: TimeInterval) -> GlucoseReading? {
            let candidate = sorted.min {
                abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
            }
            guard let c = candidate,
                  abs(c.date.timeIntervalSince(target)) <= tolerance else { return nil }
            return c
        }

        var factorsByTier: [Int: [Double]] = [:]

        for dose in treatments {
            guard dose.kind == .insulin, dose.insulinType == .rapide,
                  let units = dose.insulinUnits, units > 0 else { continue }
            let t0 = dose.date

            // Correction « pure » uniquement : pas de glucides dont l'absorption
            // chevauche la fenêtre de mesure…
            let carbsInterfere = treatments.contains {
                $0.kind == .carbs
                    && $0.date > t0.addingTimeInterval(-FeatureExtractor.carbAbsorptionDuration)
                    && $0.date < t0.addingTimeInterval(measureDelay + measureTolerance)
            }
            guard !carbsInterfere else { continue }

            // …ni d'autre rapide/mixte qui cumulerait son effet.
            let otherInsulinInterferes = treatments.contains {
                $0.id != dose.id && $0.kind == .insulin
                    && ($0.insulinType == .rapide || $0.insulinType == .mixte)
                    && abs($0.date.timeIntervalSince(t0)) < FeatureExtractor.rapidInsulinDuration
            }
            guard !otherInsulinInterferes else { continue }

            // Glycémie au moment de la dose et en fin d'action
            guard let start = reading(near: t0, tolerance: 15 * 60),
                  let end = reading(near: t0.addingTimeInterval(measureDelay),
                                    tolerance: measureTolerance) else { continue }

            // Baisse observée, extrapolée à 100 % de l'action (mesure à 87,5 %)
            let absorbed = min(measureDelay / FeatureExtractor.rapidInsulinDuration, 1)
            let totalDrop = (start.value - end.value) / absorbed
            guard totalDrop > 5 else { continue } // pas d'effet mesurable → inexploitable

            let unitsPer30 = min(max(units * 30 / totalDrop, 0.25), 10)
            factorsByTier[tier(for: start.value), default: []].append(unitsPer30)
        }

        // Médiane par palier (robuste aux journées atypiques)
        return factorsByTier.compactMap { tier, factors in
            guard factors.count >= minimumEvents else { return nil }
            let s = factors.sorted()
            let median = s.count.isMultiple(of: 2)
                ? (s[s.count / 2 - 1] + s[s.count / 2]) / 2
                : s[s.count / 2]
            return CorrectionEstimate(tier: tier, unitsPer30: median, eventCount: factors.count)
        }
        .sorted { $0.tier < $1.tier }
    }
}
