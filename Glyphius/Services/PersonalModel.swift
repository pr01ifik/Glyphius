import Foundation

/// Apprentissage personnel du modèle de prédiction.
///
/// Recalcule les 6 coefficients de la régression sur l'historique réel de
/// l'utilisateur (mêmes features que le modèle Core ML générique). Plus tu
/// accumules de données, plus le modèle reflète TA physiologie.
///
/// Tout est local et transparent — c'est une régression linéaire par moindres
/// carrés, le même calcul que l'entraînement Python d'origine.
struct PersonalModel: Codable, Sendable {
    /// 7 valeurs : 6 coefficients de features + 1 biais.
    var coefficients: [Double]
    /// Nombre de mesures utilisées pour ce modèle.
    var trainedOnCount: Int
    /// Date du dernier entraînement.
    var lastTrained: Date

    /// Coefficients génériques de départ (issus de l'entraînement Python).
    static let generic = PersonalModel(
        coefficients: [0.754, 0.568, 1.575, 0.097, -0.257, -0.13, 21.609],
        trainedOnCount: 0,
        lastTrained: .distantPast
    )

    /// Prédit à partir d'une fenêtre de features.
    func predict(features: [Double]) -> Double {
        var sum = coefficients[6] // biais
        for i in 0..<6 {
            sum += coefficients[i] * features[i]
        }
        return min(max(sum, 40), 350)
    }
}

/// Entraîne un PersonalModel sur l'historique de l'utilisateur.
struct PersonalTrainer: Sendable {
    private let window = 12
    private let horizonSteps = 6   // +30 min à 5 min/pas
    private let minSamples = 200   // données minimales avant de personnaliser

    /// Tente d'entraîner un modèle personnel. Renvoie nil si pas assez de données.
    func train(on history: [GlucoseReading]) -> PersonalModel? {
        let values = history.sorted { $0.date < $1.date }.map { $0.value }
        guard values.count >= window + horizonSteps + minSamples else {
            return nil
        }

        // Construit les paires (features, cible) par fenêtre glissante
        var featureRows: [[Double]] = []
        var targets: [Double] = []

        let maxStart = values.count - window - horizonSteps
        for s in 0..<maxStart {
            let win = Array(values[s..<(s + window)])
            let target = values[s + window + horizonSteps - 1]
            featureRows.append(PredictionService.computeFeatures(win))
            targets.append(target)
        }

        guard featureRows.count >= minSamples else { return nil }

        // Résolution des moindres carrés : (AᵀA)⁻¹ Aᵀ y
        // A = [features | 1]
        guard let coeffs = solveLeastSquares(featureRows, targets) else { return nil }

        return PersonalModel(
            coefficients: coeffs,
            trainedOnCount: featureRows.count,
            lastTrained: Date()
        )
    }

    // MARK: - Algèbre linéaire (moindres carrés via équations normales)

    /// Résout A·x = y au sens des moindres carrés. A a 7 colonnes (6 features + biais).
    private func solveLeastSquares(_ rows: [[Double]], _ y: [Double]) -> [Double]? {
        let n = rows.count
        let cols = 7

        // Construit A (n×7) avec colonne de biais
        var A = [[Double]](repeating: [Double](repeating: 0, count: cols), count: n)
        for i in 0..<n {
            for j in 0..<6 { A[i][j] = rows[i][j] }
            A[i][6] = 1.0
        }

        // AᵀA (7×7) et Aᵀy (7)
        var AtA = [[Double]](repeating: [Double](repeating: 0, count: cols), count: cols)
        var Aty = [Double](repeating: 0, count: cols)
        for i in 0..<n {
            for a in 0..<cols {
                Aty[a] += A[i][a] * y[i]
                for b in 0..<cols {
                    AtA[a][b] += A[i][a] * A[i][b]
                }
            }
        }

        // Régularisation légère (ridge) pour la stabilité numérique
        for d in 0..<cols { AtA[d][d] += 1e-3 }

        return solveLinearSystem(AtA, Aty)
    }

    /// Résout un système linéaire par élimination de Gauss-Jordan.
    private func solveLinearSystem(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        let n = rhs.count
        var m = matrix
        var b = rhs

        for col in 0..<n {
            // Pivot partiel
            var pivot = col
            for r in (col + 1)..<n where abs(m[r][col]) > abs(m[pivot][col]) {
                pivot = r
            }
            guard abs(m[pivot][col]) > 1e-12 else { return nil }
            m.swapAt(col, pivot)
            b.swapAt(col, pivot)

            // Normalise la ligne pivot
            let pivotVal = m[col][col]
            for j in 0..<n { m[col][j] /= pivotVal }
            b[col] /= pivotVal

            // Élimine les autres lignes
            for r in 0..<n where r != col {
                let factor = m[r][col]
                for j in 0..<n { m[r][j] -= factor * m[col][j] }
                b[r] -= factor * b[col]
            }
        }
        return b
    }
}

/// Persistance du modèle personnel.
enum PersonalModelStore {
    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("personal_model.json")
    }

    static func save(_ model: PersonalModel) {
        if let data = try? JSONEncoder().encode(model) {
            try? data.write(to: fileURL)
        }
    }

    static func load() -> PersonalModel {
        guard let data = try? Data(contentsOf: fileURL),
              let model = try? JSONDecoder().decode(PersonalModel.self, from: data) else {
            return .generic
        }
        return model
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
