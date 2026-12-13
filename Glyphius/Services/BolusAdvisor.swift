import Foundation

/// Conseil de dose produit par l'IA interne (calcul 100 % local).
struct BolusAdvice: Equatable {
    /// Glycémie de départ du calcul (mg/dL).
    let currentBG: Double
    /// UI pour faire baisser la glycémie de 30 mg/dL au niveau actuel.
    let stepUnits: Double
    /// UI pour ramener la glycémie jusqu'à la cible (0 si déjà dans la cible).
    let correctionUnits: Double
    /// Glucides récents pris en compte (g) — repas en cours ou qui vient d'être saisi.
    let mealCarbs: Double
    /// UI pour couvrir ces glucides (ratio insuline/glucides des réglages).
    let mealUnits: Double
    /// Dernière insuline rapide encore active (< 2 h) — risque de cumul de doses.
    let recentRapid: TreatmentEntry?

    /// Dose totale suggérée, arrondie au demi-UI.
    var totalUnits: Double {
        ((correctionUnits + mealUnits) * 2).rounded() / 2
    }
}

/// IA interne de dosage : combine la correction par palier de glycémie et la
/// couverture des glucides mangés en même temps. Aucune donnée ne sort de l'appareil.
enum BolusAdvisor {
    /// Fenêtre pendant laquelle des glucides saisis comptent comme "je mange en même temps".
    static let carbWindow: TimeInterval = 45 * 60
    /// Fenêtre pendant laquelle une insuline rapide déjà injectée est signalée.
    static let rapidWindow: TimeInterval = 2 * 3600

    /// UI nécessaires pour baisser de 30 mg/dL, selon le palier de glycémie.
    /// (défaut nil = Settings.shared, résolu en contexte MainActor)
    @MainActor
    static func factorPer30(at bg: Double, settings: Settings? = nil) -> Double {
        let settings = settings ?? .shared
        switch bg {
        case ..<250: return settings.correctionAt180
        case ..<300: return settings.correctionAt250
        case ..<350: return settings.correctionAt300
        case ..<400: return settings.correctionAt350
        default:     return settings.correctionAt400
        }
    }

    /// Libellé du palier actif, en g/L (convention française).
    static func tierLabel(at bg: Double) -> String {
        switch bg {
        case ..<250: return String(localized: "≈ 1,80 g/L")
        case ..<300: return String(localized: "≈ 2,50 g/L")
        case ..<350: return String(localized: "≈ 3,00 g/L")
        case ..<400: return String(localized: "≈ 3,50 g/L")
        default:     return String(localized: "> 4,00 g/L")
        }
    }

    /// Calcule le conseil de dose pour la glycémie actuelle et le journal.
    ///
    /// La correction descend palier par palier : chaque tranche de 30 mg/dL
    /// coûte le facteur du palier où elle se trouve, car la sensibilité à
    /// l'insuline change avec le niveau de glycémie.
    @MainActor
    static func advise(
        currentBG: Double,
        entries: [TreatmentEntry],
        now: Date = .now,
        settings: Settings? = nil
    ) -> BolusAdvice {
        let settings = settings ?? .shared
        // Correction complète : de la glycémie actuelle jusqu'à la cible,
        // par tranches de 30 mg/dL au facteur du palier courant.
        let target = settings.correctionTarget
        var bg = currentBG
        var correction = 0.0
        while bg > target {
            let step = min(30, bg - target)
            correction += factorPer30(at: bg, settings: settings) * (step / 30)
            bg -= step
        }

        // Glucides "en même temps" : entrées du journal dans la fenêtre récente.
        let mealCarbs = entries
            .filter { $0.kind == .carbs && now.timeIntervalSince($0.date) < carbWindow && $0.date <= now }
            .compactMap(\.carbsGrams)
            .reduce(0, +)
        let mealUnits = mealCarbs * settings.unitsPerGramCarb

        // Insuline rapide encore active → on la signale pour éviter le cumul.
        let recentRapid = entries.first {
            $0.kind == .insulin && $0.insulinType == .rapide
                && now.timeIntervalSince($0.date) < rapidWindow && $0.date <= now
        }

        return BolusAdvice(
            currentBG: currentBG,
            stepUnits: factorPer30(at: currentBG, settings: settings),
            correctionUnits: correction,
            mealCarbs: mealCarbs,
            mealUnits: mealUnits,
            recentRapid: recentRapid
        )
    }
}
