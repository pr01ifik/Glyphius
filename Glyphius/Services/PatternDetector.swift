import Foundation

/// Détecte des patterns récurrents dans l'historique glycémique.
/// Analyse statistique simple, locale, sans ML — transparente et explicable.
///
/// ⚠️ Observations indicatives, pas un diagnostic. À discuter avec un soignant.
struct PatternDetector: Sendable {

    /// Un pattern détecté, prêt à afficher.
    struct Pattern: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let severity: Severity

        enum Severity { case info, attention }
    }

    /// Analyse l'historique et renvoie les patterns notables.
    func analyze(_ readings: [GlucoseReading]) -> [Pattern] {
        guard readings.count >= 12 else { return [] }
        var patterns: [Pattern] = []

        patterns.append(contentsOf: detectTimeOfDayLows(readings))
        patterns.append(contentsOf: detectVariability(readings))
        patterns.append(contentsOf: detectTimeInRange(readings))

        return patterns
    }

    // MARK: - Hypos récurrentes par tranche horaire

    private func detectTimeOfDayLows(_ readings: [GlucoseReading]) -> [Pattern] {
        let calendar = Calendar.current
        // Regroupe les mesures basses (<70) par heure de la journée
        var lowsByHour: [Int: Int] = [:]
        var totalByHour: [Int: Int] = [:]

        for r in readings {
            let hour = calendar.component(.hour, from: r.date)
            totalByHour[hour, default: 0] += 1
            if r.value < 70 {
                lowsByHour[hour, default: 0] += 1
            }
        }

        var result: [Pattern] = []
        for (hour, lows) in lowsByHour where lows >= 2 {
            let total = totalByHour[hour] ?? 1
            let ratio = Double(lows) / Double(total)
            if ratio > 0.2 {
                result.append(Pattern(
                    title: String(localized: "Hypos fréquentes vers \(hour)h"),
                    detail: String(localized: "Plusieurs mesures basses détectées autour de cette heure."),
                    severity: .attention
                ))
            }
        }
        return result
    }

    // MARK: - Variabilité glycémique

    private func detectVariability(_ readings: [GlucoseReading]) -> [Pattern] {
        let values = readings.map { $0.value }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count)
        let std = sqrt(variance)
        // Coefficient de variation (CV) — repère clinique courant
        let cv = std / mean * 100

        if cv > 36 {
            return [Pattern(
                title: String(localized: "Glycémie instable"),
                detail: String(localized: "Tes variations sont importantes sur la période (CV \(Int(cv))%). Une glycémie plus stable est généralement recherchée."),
                severity: .attention
            )]
        }
        return [Pattern(
            title: String(localized: "Glycémie plutôt stable"),
            detail: String(localized: "Tes variations restent modérées sur la période (CV \(Int(cv))%)."),
            severity: .info
        )]
    }

    // MARK: - Temps dans la cible

    private func detectTimeInRange(_ readings: [GlucoseReading]) -> [Pattern] {
        let inRange = readings.filter { $0.value >= 70 && $0.value <= 180 }.count
        let ratio = Double(inRange) / Double(readings.count) * 100

        return [Pattern(
            title: String(localized: "Temps dans la cible : \(Int(ratio))%"),
            detail: String(localized: "Part des mesures entre 70 et 180 mg/dL sur la période."),
            severity: ratio >= 70 ? .info : .attention
        )]
    }
}
