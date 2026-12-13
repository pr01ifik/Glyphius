import Foundation
import SwiftUI
import Combine

/// Paramètres réglables de l'app, persistés dans UserDefaults.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    /// Seuil bas (hypo) — en dessous = rouge. Défaut 70 mg/dL.
    @AppStorage("lowThreshold") var low: Double = 70 {
        willSet { objectWillChange.send() }
    }

    /// Seuil haut (hyper) — au dessus = orange. Défaut 180 mg/dL.
    @AppStorage("highThreshold") var high: Double = 180 {
        willSet { objectWillChange.send() }
    }

    /// Règle de calcul d'insuline : nombre d'UI d'insuline rapide par tranche
    /// de glucides (`carbsPerUnit`). Défaut : 1,5 UI pour 10 g.
    @AppStorage("insulinUnitsPerRatio") var insulinUnits: Double = 1.5 {
        willSet { objectWillChange.send() }
    }

    /// Grammes de glucides couverts par `insulinUnits` UI. Défaut 10 g.
    @AppStorage("insulinCarbsPerRatio") var insulinCarbs: Double = 10 {
        willSet { objectWillChange.send() }
    }

    /// Ratio effectif : UI d'insuline rapide par gramme de glucides.
    var unitsPerGramCarb: Double {
        guard insulinCarbs > 0 else { return 0 }
        return insulinUnits / insulinCarbs
    }

    // MARK: - Sensibilité de correction par palier
    //
    // UI d'insuline rapide nécessaires pour faire baisser la glycémie de
    // 30 mg/dL, selon le niveau de départ : plus la glycémie est haute,
    // plus la résistance à l'insuline augmente, donc plus il faut d'UI.
    // Paliers exprimés côté UI en g/L (convention française) :
    // 1,80 / 2,50 / 3,00 / 3,50 / > 4,00 g/L.

    /// UI pour -30 mg/dL quand la glycémie est autour de 1,80 g/L (180 mg/dL).
    @AppStorage("correctionAt180") var correctionAt180: Double = 1.0 {
        willSet { objectWillChange.send() }
    }

    /// UI pour -30 mg/dL autour de 2,50 g/L (250 mg/dL).
    @AppStorage("correctionAt250") var correctionAt250: Double = 1.0 {
        willSet { objectWillChange.send() }
    }

    /// UI pour -30 mg/dL autour de 3,00 g/L (300 mg/dL).
    @AppStorage("correctionAt300") var correctionAt300: Double = 1.0 {
        willSet { objectWillChange.send() }
    }

    /// UI pour -30 mg/dL autour de 3,50 g/L (350 mg/dL).
    @AppStorage("correctionAt350") var correctionAt350: Double = 1.0 {
        willSet { objectWillChange.send() }
    }

    /// UI pour -30 mg/dL au-delà de 4,00 g/L (400+ mg/dL).
    @AppStorage("correctionAt400") var correctionAt400: Double = 1.0 {
        willSet { objectWillChange.send() }
    }

    /// Glycémie visée par une correction complète. Défaut 120 mg/dL.
    @AppStorage("correctionTarget") var correctionTarget: Double = 120 {
        willSet { objectWillChange.send() }
    }

    /// Ajustement automatique des facteurs de correction par l'IA
    /// (CorrectionLearner). Désactivable pour un contrôle 100 % manuel.
    @AppStorage("autoTuneCorrections") var autoTuneCorrections: Bool = true {
        willSet { objectWillChange.send() }
    }

    /// Accès par palier (180/250/300/350/400) — utilisé par l'ajustement auto.
    func correctionFactor(forTier tier: Int) -> Double {
        switch tier {
        case 180: return correctionAt180
        case 250: return correctionAt250
        case 300: return correctionAt300
        case 350: return correctionAt350
        default:  return correctionAt400
        }
    }

    func setCorrectionFactor(_ value: Double, forTier tier: Int) {
        switch tier {
        case 180: correctionAt180 = value
        case 250: correctionAt250 = value
        case 300: correctionAt300 = value
        case 350: correctionAt350 = value
        default:  correctionAt400 = value
        }
    }

    private init() {}
}
