import SwiftUI
import Charts

/// Graphe de l'historique glycémique, inspiré de LibreLinkUp :
/// zone cible teintée, seuils en pointillés, courbe lissée avec dégradé,
/// point de la dernière mesure mis en avant. Seuils réglables via Settings.
struct HistoryChartView: View {
    let readings: [GlucoseReading]
    var treatments: [TreatmentEntry] = []
    @ObservedObject private var settings = Settings.shared

    private let amber = Theme.accent

    /// Fenêtre affichée : les dernières 24 heures uniquement.
    /// (L'historique complet reste stocké pour l'entraînement de l'IA.)
    private var windowed: [GlucoseReading] {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        return readings.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
    }

    /// Traitements dans la même fenêtre de 24 h que la courbe.
    private var windowedTreatments: [TreatmentEntry] {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        return treatments.filter { $0.date >= cutoff }
    }

    /// Entrées du journal rapprochées (≤ 25 min) regroupées en un seul badge,
    /// pour que repas + insuline pris ensemble ne se chevauchent pas.
    private struct TreatmentCluster: Identifiable {
        let id: UUID
        let date: Date
        var entries: [TreatmentEntry]
    }

    private var treatmentClusters: [TreatmentCluster] {
        var result: [TreatmentCluster] = []
        for t in windowedTreatments.sorted(by: { $0.date < $1.date }) {
            if var last = result.last, t.date.timeIntervalSince(last.date) <= 25 * 60 {
                last.entries.append(t)
                result[result.count - 1] = last
            } else {
                result.append(TreatmentCluster(id: t.id, date: t.date, entries: [t]))
            }
        }
        return result
    }

    /// Plafond dynamique : 250 par défaut, étendu si des mesures dépassent.
    private var yMax: Double {
        let dataMax = windowed.map(\.value).max() ?? 0
        return max(250, (dataMax + 30).rounded(.up))
    }

    var body: some View {
        let windowed = self.windowed
        if windowed.count < 2 {
            VStack(spacing: 8) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("Pas encore assez de points pour tracer la courbe")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            Chart {
                // Zone cible (verte, discrète)
                RectangleMark(
                    yStart: .value("bas", settings.low),
                    yEnd: .value("haut", settings.high)
                )
                .foregroundStyle(.green.opacity(0.10))

                // Seuils en pointillés, comme LibreLinkUp
                RuleMark(y: .value("Seuil bas", settings.low))
                    .foregroundStyle(.red.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                RuleMark(y: .value("Seuil haut", settings.high))
                    .foregroundStyle(.orange.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))

                // Dégradé sous la courbe
                ForEach(windowed) { reading in
                    AreaMark(
                        x: .value("Heure", reading.date),
                        y: .value("Glycémie", reading.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [amber.opacity(0.22), .clear],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                }

                // La courbe
                ForEach(windowed) { reading in
                    LineMark(
                        x: .value("Heure", reading.date),
                        y: .value("Glycémie", reading.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.white)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }

                // Dernière mesure : point coloré selon la zone
                if let last = windowed.last {
                    PointMark(
                        x: .value("Heure", last.date),
                        y: .value("Glycémie", last.value)
                    )
                    .symbolSize(120)
                    .foregroundStyle(pointColor(last.value))
                }

                // Événements du journal : injections et repas, ancrés en bas du
                // graphe avec un trait vertical discret vers la courbe.
                ForEach(treatmentClusters) { cluster in
                    RuleMark(x: .value("Heure", cluster.date))
                        .foregroundStyle(markerColor(cluster.entries[0]).opacity(0.18))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    PointMark(
                        x: .value("Heure", cluster.date),
                        y: .value("Glycémie", 44)
                    )
                    .symbolSize(0)
                    .annotation(position: .top, spacing: 0) {
                        markerBadge(cluster)
                    }
                }
            }
            .chartYScale(domain: 40...yMax)
            .chartYAxis {
                AxisMarks(values: [settings.low, settings.high, 250]) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    AxisValueLabel()
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.04))
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func pointColor(_ value: Double) -> Color {
        if value < settings.low { return .red }
        if value > settings.high { return .orange }
        return .green
    }

    // MARK: - Marqueurs du journal (injections + repas)

    private func markerColor(_ t: TreatmentEntry) -> Color {
        switch t.kind {
        case .insulin: return t.insulinType == .rapide ? .cyan : .purple
        case .carbs:   return .orange
        }
    }

    /// Badge au pied du graphe : une ligne icône + valeur par entrée du groupe.
    private func markerBadge(_ cluster: TreatmentCluster) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(cluster.entries) { t in
                HStack(spacing: 3) {
                    Image(systemName: t.kind == .insulin ? "syringe.fill" : "fork.knife")
                        .font(.system(size: 8, weight: .bold))
                    Text(markerLabel(t))
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .fixedSize()
                }
                .foregroundStyle(markerColor(t))
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(markerColor(cluster.entries[0]).opacity(0.4), lineWidth: 0.5))
    }

    private func markerLabel(_ t: TreatmentEntry) -> String {
        func fmt(_ v: Double) -> String {
            v.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(v))
                : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
        }
        switch t.kind {
        case .insulin: return "\(fmt(t.insulinUnits ?? 0)) UI"
        case .carbs:   return "\(fmt(t.carbsGrams ?? 0)) g"
        }
    }
}
