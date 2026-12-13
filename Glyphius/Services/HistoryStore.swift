import Foundation

/// Stockage local persistant de l'historique glycémique.
/// Accumule les mesures au fil du temps pour alimenter l'apprentissage du modèle.
/// Tout reste sur l'appareil — aucune donnée ne part ailleurs.
actor HistoryStore {
    static let shared = HistoryStore()

    private let fileURL: URL
    private let maxReadings = 10_000   // ~5 semaines à une mesure / 5 min

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("glucose_history.json")
    }

    /// Charge tout l'historique stocké.
    func load() -> [GlucoseReading] {
        guard let data = try? Data(contentsOf: fileURL),
              let readings = try? JSONDecoder().decode([GlucoseReading].self, from: data) else {
            return []
        }
        return readings
    }

    /// Fusionne de nouvelles mesures avec l'existant (dédoublonnage par timestamp).
    func merge(_ newReadings: [GlucoseReading]) {
        var all = load()
        let existingTimestamps = Set(all.map { $0.timestamp })
        let toAdd = newReadings.filter { !existingTimestamps.contains($0.timestamp) }
        guard !toAdd.isEmpty else { return }

        all.append(contentsOf: toAdd)
        all.sort { $0.date < $1.date }

        // Garde seulement les N plus récentes
        if all.count > maxReadings {
            all = Array(all.suffix(maxReadings))
        }

        if let data = try? JSONEncoder().encode(all) {
            try? data.write(to: fileURL)
        }
    }

    /// Nombre de jours couverts par l'historique stocké.
    func daysCovered() -> Int {
        let readings = load()
        guard let first = readings.first?.date,
              let last = readings.last?.date else { return 0 }
        return Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
    }

    /// Nombre total de mesures stockées.
    func count() -> Int {
        load().count
    }

    /// Efface tout (ex. déconnexion).
    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
