//
//  FeatureExtractor.swift
//  Glyphius — ML v2
//
//  Extraction de 16 features : 12 depuis la fenêtre de lectures glycémiques
//  + 4 depuis le journal de traitement (insuline active, glucides en cours
//  d'absorption). C'est ce qui permet au modèle d'apprendre TA réponse
//  personnelle à l'insuline et aux repas.
//  Utilisé à la fois pour l'entraînement (PersonalModelV2) et l'inférence (EnsemblePredictor).
//

import Foundation

struct FeatureExtractor: Sendable {

    static let featureCount = 16

    // Durées d'action approximatives, pour les décroissances linéaires
    static let rapidInsulinDuration: TimeInterval = 4 * 3600   // rapide ≈ 4 h
    static let slowInsulinDuration: TimeInterval = 24 * 3600   // lente ≈ 24 h
    static let carbAbsorptionDuration: TimeInterval = 3 * 3600 // repas ≈ 3 h

    /// Extrait le vecteur de features depuis une fenêtre de lectures.
    /// - Parameters:
    ///   - readings: lectures triées par date croissante, la dernière étant la plus récente.
    ///     Requiert au moins ~60 minutes d'historique pour des features complètes.
    ///   - treatments: journal insuline/glucides. Seules les entrées antérieures à la
    ///     dernière lecture comptent — indispensable pour l'entraînement sur des
    ///     ancres historiques (pas de fuite du futur).
    /// - Returns: vecteur [Double] de taille 16, ou nil si données insuffisantes.
    static func extract(from readings: [GlucoseReading],
                        treatments: [TreatmentEntry] = []) -> [Double]? {
        guard readings.count >= 4, let last = readings.last else { return nil }

        let now = last.date
        let current = last.value

        // Valeurs à des instants passés (interpolation au plus proche)
        func valueAt(minutesAgo: Double) -> Double? {
            let target = now.addingTimeInterval(-minutesAgo * 60)
            // plus proche lecture dans une tolérance de 6 minutes
            let candidate = readings.min(by: {
                abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
            })
            guard let c = candidate, abs(c.date.timeIntervalSince(target)) <= 6 * 60 else { return nil }
            return c.value
        }

        // Pente en mg/dL par minute sur une fenêtre donnée
        func slope(overMinutes m: Double) -> Double {
            let cutoff = now.addingTimeInterval(-m * 60)
            let window = readings.filter { $0.date >= cutoff }
            guard window.count >= 2 else { return 0 }
            // régression linéaire simple valeur ~ temps
            let t0 = window.first!.date
            let xs = window.map { $0.date.timeIntervalSince(t0) / 60.0 }
            let ys = window.map { $0.value }
            let n = Double(xs.count)
            let sumX = xs.reduce(0, +), sumY = ys.reduce(0, +)
            let sumXY = zip(xs, ys).map(*).reduce(0, +)
            let sumXX = xs.map { $0 * $0 }.reduce(0, +)
            let denom = n * sumXX - sumX * sumX
            guard abs(denom) > 1e-9 else { return 0 }
            return (n * sumXY - sumX * sumY) / denom
        }

        let slope10 = slope(overMinutes: 10)
        let slope30 = slope(overMinutes: 30)
        let slope60 = slope(overMinutes: 60)
        let accel = slope10 - slope30 // la tendance récente s'écarte-t-elle de la tendance moyenne ?

        // EWMA (exponentially weighted moving average) courte et longue
        func ewma(alpha: Double) -> Double {
            var value = readings.first!.value
            for r in readings.dropFirst() {
                value = alpha * r.value + (1 - alpha) * value
            }
            return value
        }
        let ewmaShort = ewma(alpha: 0.4)
        let ewmaLong = ewma(alpha: 0.1)

        // Écart-type sur les 30 dernières minutes
        let cutoff30 = now.addingTimeInterval(-30 * 60)
        let recent = readings.filter { $0.date >= cutoff30 }.map { $0.value }
        let mean30 = recent.reduce(0, +) / Double(max(recent.count, 1))
        let variance = recent.map { ($0 - mean30) * ($0 - mean30) }.reduce(0, +) / Double(max(recent.count - 1, 1))
        let std30 = sqrt(max(variance, 0))

        // Deltas retardés
        let delta15 = valueAt(minutesAgo: 15).map { current - $0 } ?? slope30 * 15
        let delta30 = valueAt(minutesAgo: 30).map { current - $0 } ?? slope30 * 30

        // Encodage circadien : heure de la journée en sin/cos
        let calendar = Calendar.current
        let hour = Double(calendar.component(.hour, from: now))
        let minute = Double(calendar.component(.minute, from: now))
        let dayFraction = (hour + minute / 60.0) / 24.0
        let timeSin = sin(2 * .pi * dayFraction)
        let timeCos = cos(2 * .pi * dayFraction)

        // Features de traitement, évaluées à l'instant de la dernière lecture
        let (iobRapid, iobSlow) = insulinOnBoard(treatments, at: now)
        let cob = carbsOnBoard(treatments, at: now)
        let minsSinceCarbs = minutesSinceLastCarbs(treatments, at: now)

        return [
            current,         // 0
            slope10,         // 1
            slope30,         // 2
            slope60,         // 3
            accel,           // 4
            ewmaShort,       // 5
            ewmaLong,        // 6
            std30,           // 7
            delta15,         // 8
            delta30,         // 9
            timeSin,         // 10
            timeCos,         // 11
            iobRapid,        // 12 — UI d'insuline rapide encore actives
            iobSlow,         // 13 — UI d'insuline lente encore actives
            cob,             // 14 — g de glucides en cours d'absorption
            minsSinceCarbs   // 15 — minutes depuis le dernier repas (cap 360)
        ]
    }

    // MARK: - Features de traitement

    /// Insuline encore active à l'instant t (décroissance linéaire sur la durée d'action).
    /// Une mixte compte pour moitié rapide, moitié lente ; « autre » est traitée en lente.
    static func insulinOnBoard(_ treatments: [TreatmentEntry], at now: Date) -> (rapid: Double, slow: Double) {
        var rapid = 0.0
        var slow = 0.0
        for t in treatments where t.kind == .insulin {
            guard let units = t.insulinUnits else { continue }
            let age = now.timeIntervalSince(t.date)
            guard age >= 0 else { continue } // entrée future par rapport à l'ancre → ignorée
            switch t.insulinType {
            case .rapide:
                rapid += units * max(0, 1 - age / rapidInsulinDuration)
            case .mixte:
                rapid += 0.5 * units * max(0, 1 - age / rapidInsulinDuration)
                slow  += 0.5 * units * max(0, 1 - age / slowInsulinDuration)
            default:
                slow += units * max(0, 1 - age / slowInsulinDuration)
            }
        }
        return (rapid, slow)
    }

    /// Glucides encore en cours d'absorption à l'instant t (décroissance linéaire ≈ 3 h).
    static func carbsOnBoard(_ treatments: [TreatmentEntry], at now: Date) -> Double {
        treatments.reduce(0.0) { acc, t in
            guard t.kind == .carbs, let grams = t.carbsGrams else { return acc }
            let age = now.timeIntervalSince(t.date)
            guard age >= 0, age < carbAbsorptionDuration else { return acc }
            return acc + grams * (1 - age / carbAbsorptionDuration)
        }
    }

    /// Minutes écoulées depuis la dernière prise de glucides, plafonnées à 6 h.
    /// (le plafond évite qu'une longue période sans repas écrase la feature)
    static func minutesSinceLastCarbs(_ treatments: [TreatmentEntry], at now: Date) -> Double {
        let lastMeal = treatments
            .filter { $0.kind == .carbs && $0.date <= now }
            .map(\.date)
            .max()
        guard let lastMeal else { return 360 }
        return min(now.timeIntervalSince(lastMeal) / 60, 360)
    }
}
