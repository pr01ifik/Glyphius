import SwiftUI

/// Carte d'insights de l'IA locale : prévisions multi-horizons (15/30/60 min),
/// score de risque, patterns.
///
/// Version v2 : accepte un tableau de GlucoseForecast au lieu d'une seule
/// prédiction. Rétro-compatible — si `forecasts` est vide, l'ancien affichage
/// mono-prédiction (`prediction`) reste utilisé.
struct InsightsView: View {
    // --- Nouveau : prévisions multi-horizons ---
    var forecasts: [GlucoseForecast] = []

    // --- Ancien : conservé pour compatibilité / repli ---
    let prediction: Double?
    let risk: RiskLevel
    let patterns: [PatternDetector.Pattern]
    var isPersonalized: Bool = false
    var modelTrainedOn: Int = 0
    var daysCovered: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            modelBadge

            // Prévisions multi-horizons si dispo, sinon ancienne carte + risque
            if !forecasts.isEmpty {
                forecastRow
                riskCard
                    .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 12) {
                    predictionCard
                    riskCard
                }
            }

            if !patterns.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Observations")
                        .font(.headline)
                        .padding(.top, 4)
                    ForEach(patterns) { pattern in
                        patternRow(pattern)
                    }
                }
            }

            Text("Aide indicative. Ne remplace pas une mesure réelle ni un avis médical. Toute décision se base sur ta glycémie mesurée.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    // MARK: - Nouveau : rangée de prévisions multi-horizons

    private var forecastRow: some View {
        HStack(spacing: 10) {
            ForEach(forecasts, id: \.horizonMinutes) { forecast in
                forecastCard(forecast)
            }
        }
    }

    private func forecastCard(_ forecast: GlucoseForecast) -> some View {
        let accent = forecastAccent(forecast)
        return VStack(spacing: 4) {
            Text("+\(forecast.horizonMinutes) min")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("\(Int(forecast.predictedValue))")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .foregroundStyle(accent)
            Text("\(Int(forecast.lowerBound))–\(Int(forecast.upperBound))")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            if forecast.hypoRisk == .high {
                Label("hypo", systemImage: "arrow.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.red)
            } else if forecast.hyperRisk == .high {
                Label("hyper", systemImage: "arrow.up")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(accent.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func forecastAccent(_ f: GlucoseForecast) -> Color {
        if f.hypoRisk == .high { return .red }
        if f.hyperRisk == .high { return .orange }
        if f.hypoRisk == .moderate || f.hyperRisk == .moderate { return .yellow }
        return .green
    }

    // MARK: - Sous-vues (conservées de la v1)

    private var modelBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: isPersonalized ? "brain.head.profile" : "cpu")
                .font(.system(size: 13))
                .foregroundStyle(isPersonalized ? .purple : .secondary)
            if isPersonalized {
                Text("Modèle personnalisé · \(daysCovered) j de tes données")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.purple)
            } else {
                Text("Modèle générique · personnalisation en cours")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background((isPersonalized ? Color.purple : Color.gray).opacity(0.10))
        .clipShape(Capsule())
    }

    private var predictionCard: some View {
        VStack(spacing: 4) {
            Text("Dans 30 min")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let prediction {
                Text("\(Int(prediction))")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Text("mg/dL")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("—")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("pas assez de données")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.blue.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var riskCard: some View {
        VStack(spacing: 8) {
            Text("Tendance")
                .font(.caption)
                .foregroundStyle(.secondary)
            Image(systemName: riskIcon)
                .font(.system(size: 28))
                .foregroundStyle(riskColor)
            Text(risk.label)
                .font(.caption2)
                .foregroundStyle(riskColor)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(riskColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func patternRow(_ pattern: PatternDetector.Pattern) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: pattern.severity == .attention ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(pattern.severity == .attention ? .orange : .blue)
                .font(.system(size: 14))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(pattern.title)
                    .font(.subheadline.weight(.medium))
                Text(pattern.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var riskColor: Color {
        switch risk {
        case .low, .high:                      return .red
        case .approachingLow, .approachingHigh: return .orange
        case .stable:                          return .green
        }
    }

    private var riskIcon: String {
        switch risk {
        case .low:             return "arrow.down.circle.fill"
        case .approachingLow:  return "arrow.down.right.circle"
        case .stable:          return "checkmark.circle.fill"
        case .approachingHigh: return "arrow.up.right.circle"
        case .high:            return "arrow.up.circle.fill"
        }
    }
}
