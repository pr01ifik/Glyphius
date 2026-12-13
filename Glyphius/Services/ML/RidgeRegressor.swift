//
//  RidgeRegressor.swift
//  Glyphius — ML v2
//
//  Régression ridge (moindres carrés régularisés L2) avec standardisation des features.
//  Résolution en forme fermée : (XᵀX + λI)·w = Xᵀy, via Gauss-Jordan.
//  Remplace l'ancien solveur moindres carrés non régularisé de PersonalModel.
//

import Foundation

struct RidgeRegressor: Codable, Sendable {

    private(set) var weights: [Double] = []   // taille featureCount + 1 (biais en dernier)
    private(set) var featureMeans: [Double] = []
    private(set) var featureStds: [Double] = []
    /// Features ayant eu de la variance à l'entraînement — les autres sont
    /// neutralisées à l'inférence (voir GlucoseMLP.featureActive).
    private(set) var featureActive: [Bool] = []
    private(set) var isTrained: Bool = false

    var lambda: Double = 1.0

    // MARK: - Entraînement

    /// Entraîne le modèle. X: [n][d], y: [n]. Retourne false si le système est insoluble.
    @discardableResult
    mutating func fit(X: [[Double]], y: [Double]) -> Bool {
        guard !X.isEmpty, X.count == y.count else { return false }
        let d = X[0].count

        // Standardisation (moyenne 0, écart-type 1) — indispensable pour que λ
        // pénalise équitablement des features d'échelles très différentes
        featureMeans = (0..<d).map { j in X.map { $0[j] }.reduce(0, +) / Double(X.count) }
        let rawStds = (0..<d).map { j -> Double in
            let m = featureMeans[j]
            let v = X.map { ($0[j] - m) * ($0[j] - m) }.reduce(0, +) / Double(max(X.count - 1, 1))
            return sqrt(max(v, 0))
        }
        featureActive = rawStds.map { $0 >= 1e-9 }
        featureStds = rawStds.map { $0 < 1e-9 ? 1.0 : $0 }
        let Xs = X.map { standardize($0) }

        // Ajout de la colonne biais
        let Xb = Xs.map { $0 + [1.0] }
        let dim = d + 1

        // A = XᵀX + λI (pas de pénalité sur le biais), b = Xᵀy
        var A = [[Double]](repeating: [Double](repeating: 0, count: dim), count: dim)
        var b = [Double](repeating: 0, count: dim)
        for row in 0..<Xb.count {
            for i in 0..<dim {
                b[i] += Xb[row][i] * y[row]
                for j in 0..<dim {
                    A[i][j] += Xb[row][i] * Xb[row][j]
                }
            }
        }
        for i in 0..<d { A[i][i] += lambda } // pas sur le biais (index d)

        guard let w = Self.gaussJordanSolve(A: A, b: b) else { return false }
        weights = w
        isTrained = true
        return true
    }

    // MARK: - Prédiction

    func predict(_ features: [Double]) -> Double? {
        guard isTrained, features.count == featureMeans.count else { return nil }
        let standardized = standardize(features)
        var result = weights.last ?? 0 // biais
        for i in 0..<standardized.count {
            result += weights[i] * standardized[i]
        }
        return result
    }

    /// Standardise en neutralisant les features sans variance d'entraînement
    /// et en bornant à ±6σ (hors distribution = extrapolation dangereuse).
    private func standardize(_ features: [Double]) -> [Double] {
        (0..<features.count).map { j in
            guard featureActive.isEmpty || featureActive[j] else { return 0 }
            let z = (features[j] - featureMeans[j]) / featureStds[j]
            return min(max(z, -GlucoseMLP.zClamp), GlucoseMLP.zClamp)
        }
    }

    // MARK: - Gauss-Jordan (même approche que la v1, avec pivot partiel)

    static func gaussJordanSolve(A: [[Double]], b: [Double]) -> [Double]? {
        let n = A.count
        var aug = A
        for i in 0..<n { aug[i].append(b[i]) }

        for col in 0..<n {
            // pivot partiel
            var pivotRow = col
            for r in (col + 1)..<n where abs(aug[r][col]) > abs(aug[pivotRow][col]) {
                pivotRow = r
            }
            guard abs(aug[pivotRow][col]) > 1e-12 else { return nil }
            aug.swapAt(col, pivotRow)

            let pivot = aug[col][col]
            for j in col..<(n + 1) { aug[col][j] /= pivot }

            for r in 0..<n where r != col {
                let factor = aug[r][col]
                guard factor != 0 else { continue }
                for j in col..<(n + 1) { aug[r][j] -= factor * aug[col][j] }
            }
        }
        return aug.map { $0[n] }
    }
}
