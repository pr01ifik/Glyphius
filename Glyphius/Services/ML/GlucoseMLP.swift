//
//  GlucoseMLP.swift
//  Glyphius — ML v2
//
//  Petit réseau de neurones (12 → 16 → 8 → 1) entraîné entièrement sur l'appareil.
//  Swift pur : forward/backward manuels, optimiseur Adam, early stopping.
//  Capture les non-linéarités que la régression ridge ne peut pas modéliser
//  (ex. la dynamique d'une hypo n'est pas symétrique à celle d'une hyper).
//

import Foundation

struct GlucoseMLP: Codable, Sendable {

    // MARK: - Architecture

    static let inputSize = FeatureExtractor.featureCount // 12
    static let hidden1 = 16
    static let hidden2 = 8

    // Poids et biais (aplatis pour Codable simple)
    private(set) var w1: [Double] = [] // [hidden1 × input]
    private(set) var b1: [Double] = []
    private(set) var w2: [Double] = [] // [hidden2 × hidden1]
    private(set) var b2: [Double] = []
    private(set) var w3: [Double] = [] // [1 × hidden2]
    private(set) var b3: Double = 0

    private(set) var featureMeans: [Double] = []
    private(set) var featureStds: [Double] = []
    /// Features ayant eu de la variance à l'entraînement. Une feature constante
    /// (ex. journal d'insuline vide dans le passé) laisse ses poids d'entrée à
    /// leur valeur aléatoire d'initialisation : si elle devient non nulle à
    /// l'inférence, la sortie explose. On la neutralise (→ 0) tant que le
    /// modèle n'a pas pu l'apprendre.
    private(set) var featureActive: [Bool] = []
    private(set) var targetMean: Double = 0
    private(set) var targetStd: Double = 1
    private(set) var isTrained: Bool = false

    /// Borne des features standardisées : au-delà de ±6σ on est très loin de la
    /// distribution d'entraînement, le réseau extrapolerait n'importe quoi.
    static let zClamp = 6.0

    // MARK: - Init des poids (He initialization)

    private mutating func initializeWeights(seed: UInt64 = 42) {
        var rng = SeededGenerator(seed: seed)
        func heInit(count: Int, fanIn: Int) -> [Double] {
            let scale = sqrt(2.0 / Double(fanIn))
            return (0..<count).map { _ in rng.nextGaussian() * scale }
        }
        w1 = heInit(count: Self.hidden1 * Self.inputSize, fanIn: Self.inputSize)
        b1 = [Double](repeating: 0, count: Self.hidden1)
        w2 = heInit(count: Self.hidden2 * Self.hidden1, fanIn: Self.hidden1)
        b2 = [Double](repeating: 0, count: Self.hidden2)
        w3 = heInit(count: Self.hidden2, fanIn: Self.hidden2)
        b3 = 0
    }

    // MARK: - Forward

    private func forward(_ x: [Double]) -> (h1: [Double], a1: [Double], h2: [Double], a2: [Double], out: Double) {
        var h1 = [Double](repeating: 0, count: Self.hidden1)
        for i in 0..<Self.hidden1 {
            var s = b1[i]
            for j in 0..<Self.inputSize { s += w1[i * Self.inputSize + j] * x[j] }
            h1[i] = s
        }
        let a1 = h1.map { max(0, $0) } // ReLU

        var h2 = [Double](repeating: 0, count: Self.hidden2)
        for i in 0..<Self.hidden2 {
            var s = b2[i]
            for j in 0..<Self.hidden1 { s += w2[i * Self.hidden1 + j] * a1[j] }
            h2[i] = s
        }
        let a2 = h2.map { max(0, $0) }

        var out = b3
        for j in 0..<Self.hidden2 { out += w3[j] * a2[j] }

        return (h1, a1, h2, a2, out)
    }

    // MARK: - Prédiction publique

    func predict(_ features: [Double]) -> Double? {
        // Le second guard invalide proprement un modèle persisté avec une
        // ancienne dimension de features (ex. 12 avant l'ajout des traitements).
        guard isTrained, features.count == Self.inputSize,
              featureMeans.count == Self.inputSize else { return nil }
        let x = standardize(features)
        let out = forward(x).out
        return out * targetStd + targetMean // dé-standardisation
    }

    private func standardize(_ features: [Double]) -> [Double] {
        standardizeRaw(features)
    }

    // MARK: - Entraînement (Adam + early stopping)

    /// Entraîne le réseau. Sépare automatiquement 15% des données (les plus récentes)
    /// en validation pour l'early stopping. Retourne la RMSE de validation, ou nil si échec.
    @discardableResult
    mutating func fit(X: [[Double]], y: [Double],
                      epochs: Int = 300,
                      batchSize: Int = 32,
                      learningRate: Double = 0.003,
                      patience: Int = 25) -> Double? {
        guard X.count >= 40, X.count == y.count else { return nil }
        let d = Self.inputSize
        guard X[0].count == d else { return nil }

        // Standardisation des features ET de la cible
        featureMeans = (0..<d).map { j in X.map { $0[j] }.reduce(0, +) / Double(X.count) }
        let rawStds = (0..<d).map { j -> Double in
            let m = featureMeans[j]
            let v = X.map { ($0[j] - m) * ($0[j] - m) }.reduce(0, +) / Double(max(X.count - 1, 1))
            return sqrt(max(v, 0))
        }
        featureActive = rawStds.map { $0 >= 1e-9 }
        featureStds = rawStds.map { $0 < 1e-9 ? 1.0 : $0 }
        targetMean = y.reduce(0, +) / Double(y.count)
        let tv = y.map { ($0 - targetMean) * ($0 - targetMean) }.reduce(0, +) / Double(max(y.count - 1, 1))
        targetStd = sqrt(max(tv, 1e-9))

        let Xs = X.map { standardizeRaw($0) }
        let ys = y.map { ($0 - targetMean) / targetStd }

        // Split temporel : validation = 15% les plus récents (jamais de shuffle
        // avant le split — les séries temporelles fuient sinon)
        let valCount = max(Int(Double(X.count) * 0.15), 5)
        let trainCount = X.count - valCount
        let XTrain = Array(Xs[0..<trainCount]), yTrain = Array(ys[0..<trainCount])
        let XVal = Array(Xs[trainCount...]), yVal = Array(ys[trainCount...])

        initializeWeights()

        // État Adam
        var adam = AdamState(w1: w1.count, b1: b1.count, w2: w2.count, b2: b2.count, w3: w3.count)
        var bestValLoss = Double.infinity
        var bestSnapshot = snapshot()
        var epochsWithoutImprovement = 0
        var rng = SeededGenerator(seed: 1337)

        for epoch in 0..<epochs {
            // Mini-batches mélangés (le shuffle intra-train est OK, le split est déjà temporel)
            var indices = Array(0..<trainCount)
            rng.shuffle(&indices)

            for batchStart in stride(from: 0, to: trainCount, by: batchSize) {
                let batchEnd = min(batchStart + batchSize, trainCount)
                let batch = indices[batchStart..<batchEnd]
                trainStep(batch: batch.map { (XTrain[$0], yTrain[$0]) },
                          adam: &adam, lr: learningRate, t: epoch + 1)
            }

            // Validation
            let valLoss = XVal.indices.map { i -> Double in
                let pred = forward(XVal[i]).out
                let e = pred - yVal[i]
                return e * e
            }.reduce(0, +) / Double(valCount)

            if valLoss < bestValLoss - 1e-6 {
                bestValLoss = valLoss
                bestSnapshot = snapshot()
                epochsWithoutImprovement = 0
            } else {
                epochsWithoutImprovement += 1
                if epochsWithoutImprovement >= patience { break }
            }
        }

        restore(bestSnapshot)
        isTrained = true
        return sqrt(bestValLoss) * targetStd // RMSE en mg/dL
    }

    private func standardizeRaw(_ features: [Double]) -> [Double] {
        (0..<features.count).map { j in
            guard featureActive.isEmpty || featureActive[j] else { return 0 }
            let z = (features[j] - featureMeans[j]) / featureStds[j]
            return min(max(z, -Self.zClamp), Self.zClamp)
        }
    }

    // MARK: - Backprop sur un mini-batch

    private mutating func trainStep(batch: [([Double], Double)], adam: inout AdamState, lr: Double, t: Int) {
        let n = Double(batch.count)
        var gw1 = [Double](repeating: 0, count: w1.count)
        var gb1 = [Double](repeating: 0, count: b1.count)
        var gw2 = [Double](repeating: 0, count: w2.count)
        var gb2 = [Double](repeating: 0, count: b2.count)
        var gw3 = [Double](repeating: 0, count: w3.count)
        var gb3 = 0.0

        for (x, target) in batch {
            let f = forward(x)
            let dOut = 2 * (f.out - target) / n // dL/dout (MSE)

            // Couche 3
            for j in 0..<Self.hidden2 {
                gw3[j] += dOut * f.a2[j]
            }
            gb3 += dOut

            // Couche 2
            var dA2 = [Double](repeating: 0, count: Self.hidden2)
            for j in 0..<Self.hidden2 { dA2[j] = dOut * w3[j] }
            var dH2 = [Double](repeating: 0, count: Self.hidden2)
            for j in 0..<Self.hidden2 { dH2[j] = f.h2[j] > 0 ? dA2[j] : 0 }

            for i in 0..<Self.hidden2 {
                for j in 0..<Self.hidden1 {
                    gw2[i * Self.hidden1 + j] += dH2[i] * f.a1[j]
                }
                gb2[i] += dH2[i]
            }

            // Couche 1
            var dA1 = [Double](repeating: 0, count: Self.hidden1)
            for j in 0..<Self.hidden1 {
                var s = 0.0
                for i in 0..<Self.hidden2 { s += dH2[i] * w2[i * Self.hidden1 + j] }
                dA1[j] = s
            }
            var dH1 = [Double](repeating: 0, count: Self.hidden1)
            for j in 0..<Self.hidden1 { dH1[j] = f.h1[j] > 0 ? dA1[j] : 0 }

            for i in 0..<Self.hidden1 {
                for j in 0..<Self.inputSize {
                    gw1[i * Self.inputSize + j] += dH1[i] * x[j]
                }
                gb1[i] += dH1[i]
            }
        }

        adam.update(&w1, grad: gw1, slot: .w1, lr: lr, t: t)
        adam.update(&b1, grad: gb1, slot: .b1, lr: lr, t: t)
        adam.update(&w2, grad: gw2, slot: .w2, lr: lr, t: t)
        adam.update(&b2, grad: gb2, slot: .b2, lr: lr, t: t)
        adam.update(&w3, grad: gw3, slot: .w3, lr: lr, t: t)
        adam.updateScalar(&b3, grad: gb3, lr: lr, t: t)
    }

    // MARK: - Snapshot pour l'early stopping

    private struct Snapshot {
        let w1: [Double], b1: [Double], w2: [Double], b2: [Double], w3: [Double], b3: Double
    }
    private func snapshot() -> Snapshot {
        Snapshot(w1: w1, b1: b1, w2: w2, b2: b2, w3: w3, b3: b3)
    }
    private mutating func restore(_ s: Snapshot) {
        w1 = s.w1; b1 = s.b1; w2 = s.w2; b2 = s.b2; w3 = s.w3; b3 = s.b3
    }
}

// MARK: - Optimiseur Adam

private struct AdamState {
    enum Slot: Int { case w1, b1, w2, b2, w3 }
    var m: [[Double]], v: [[Double]]
    var mScalar = 0.0, vScalar = 0.0
    let beta1 = 0.9, beta2 = 0.999, eps = 1e-8

    init(w1: Int, b1: Int, w2: Int, b2: Int, w3: Int) {
        let sizes = [w1, b1, w2, b2, w3]
        m = sizes.map { [Double](repeating: 0, count: $0) }
        v = sizes.map { [Double](repeating: 0, count: $0) }
    }

    mutating func update(_ params: inout [Double], grad: [Double], slot: Slot, lr: Double, t: Int) {
        let s = slot.rawValue
        let bc1 = 1 - pow(beta1, Double(t))
        let bc2 = 1 - pow(beta2, Double(t))
        for i in 0..<params.count {
            m[s][i] = beta1 * m[s][i] + (1 - beta1) * grad[i]
            v[s][i] = beta2 * v[s][i] + (1 - beta2) * grad[i] * grad[i]
            let mHat = m[s][i] / bc1
            let vHat = v[s][i] / bc2
            params[i] -= lr * mHat / (sqrt(vHat) + eps)
        }
    }

    mutating func updateScalar(_ param: inout Double, grad: Double, lr: Double, t: Int) {
        let bc1 = 1 - pow(beta1, Double(t))
        let bc2 = 1 - pow(beta2, Double(t))
        mScalar = beta1 * mScalar + (1 - beta1) * grad
        vScalar = beta2 * vScalar + (1 - beta2) * grad * grad
        param -= lr * (mScalar / bc1) / (sqrt(vScalar / bc2) + eps)
    }
}

// MARK: - Générateur aléatoire reproductible

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Box-Muller pour tirer une gaussienne N(0,1)
    mutating func nextGaussian() -> Double {
        let u1 = max(Double(next()) / Double(UInt64.max), 1e-12)
        let u2 = Double(next()) / Double(UInt64.max)
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }

    mutating func shuffle(_ array: inout [Int]) {
        for i in stride(from: array.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            array.swapAt(i, j)
        }
    }
}
