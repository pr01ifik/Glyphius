import Foundation

/// Stockage local persistant du journal de traitement (insuline + glucides).
/// Même principe que HistoryStore : tout reste sur l'appareil.
actor TreatmentStore {
    static let shared = TreatmentStore()

    private let fileURL: URL
    private let maxEntries = 5_000

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("treatments.json")
    }

    /// Charge toutes les entrées, triées de la plus récente à la plus ancienne.
    func load() -> [TreatmentEntry] {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? JSONDecoder().decode([TreatmentEntry].self, from: data) else {
            return []
        }
        return entries.sorted { $0.date > $1.date }
    }

    /// Ajoute une entrée et renvoie le journal à jour.
    @discardableResult
    func add(_ entry: TreatmentEntry) -> [TreatmentEntry] {
        var all = load()
        all.append(entry)
        all.sort { $0.date > $1.date }
        if all.count > maxEntries {
            all = Array(all.prefix(maxEntries))
        }
        save(all)
        return all
    }

    /// Supprime une entrée et renvoie le journal à jour.
    @discardableResult
    func delete(id: UUID) -> [TreatmentEntry] {
        var all = load()
        all.removeAll { $0.id == id }
        save(all)
        return all
    }

    /// Efface tout (ex. déconnexion).
    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func save(_ entries: [TreatmentEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL)
        }
    }
}
