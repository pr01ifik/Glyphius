import SwiftUI

/// Écran de paramètres : seuils glycémiques réglables.
struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @EnvironmentObject private var viewModel: GlucoseViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    thresholdRow(
                        label: "Seuil bas (hypo)",
                        help: "En dessous : zone rouge",
                        value: $settings.low,
                        range: 60...90,
                        color: .red
                    )
                    thresholdRow(
                        label: "Seuil haut (hyper)",
                        help: "Au dessus : zone orange",
                        value: $settings.high,
                        range: 140...200,
                        color: .orange
                    )
                } header: {
                    Text("Seuils glycémiques")
                } footer: {
                    Text("Entre les deux seuils, c'est la zone cible (verte). Ces réglages s'appliquent au graphe et aux alertes.")
                }

                Section {
                    Stepper(value: $settings.insulinUnits, in: 0.5...10, step: 0.5) {
                        HStack {
                            Image(systemName: "syringe.fill")
                                .foregroundStyle(.cyan)
                            Text("Insuline rapide")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(formatNumber(settings.insulinUnits)) UI")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Stepper(value: $settings.insulinCarbs, in: 5...30, step: 1) {
                        HStack {
                            Image(systemName: "carrot.fill")
                                .foregroundStyle(.orange)
                            Text("pour")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(formatNumber(settings.insulinCarbs)) g de glucides")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Text("Règle actuelle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(formatNumber(settings.insulinUnits)) UI / \(formatNumber(settings.insulinCarbs)) g")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.cyan)
                    }
                } header: {
                    Text("Règle de calcul d'insuline")
                } footer: {
                    Text("Dose = (glucides du repas ÷ \(formatNumber(settings.insulinCarbs))) × \(formatNumber(settings.insulinUnits)) UI, arrondie au demi-UI. Ce ratio t'est propre — demande-le à ton diabétologue et ajuste-le ici.")
                }

                Section {
                    Toggle(isOn: $settings.autoTuneCorrections) {
                        HStack {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(.purple)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Ajustement automatique par l'IA")
                                    .font(.subheadline.weight(.medium))
                                Text("Calibré sur tes corrections réelles")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    correctionRow("≈ 1,80 g/L", tier: 180, detail: "180 mg/dL", value: $settings.correctionAt180)
                    correctionRow("≈ 2,50 g/L", tier: 250, detail: "250 mg/dL", value: $settings.correctionAt250)
                    correctionRow("≈ 3,00 g/L", tier: 300, detail: "300 mg/dL", value: $settings.correctionAt300)
                    correctionRow("≈ 3,50 g/L", tier: 350, detail: "350 mg/dL", value: $settings.correctionAt350)
                    correctionRow("> 4,00 g/L", tier: 400, detail: "400+ mg/dL", value: $settings.correctionAt400)
                } header: {
                    Text("Sensibilité de correction")
                } footer: {
                    Text("UI d'insuline rapide nécessaires pour faire baisser ta glycémie de 30 mg/dL, selon ton niveau de départ. Quand l'ajustement auto est activé, l'IA affine ces valeurs à partir de tes corrections pures (rapide sans repas autour) — tu peux aussi les régler à la main à tout moment. À valider avec ton diabétologue.")
                }

                Section {
                    thresholdRow(
                        label: "Cible de correction",
                        help: "Glycémie visée quand l'IA calcule une correction complète",
                        value: $settings.correctionTarget,
                        range: 90...140,
                        color: .green
                    )
                } header: {
                    Text("Cible de correction")
                }
            }
            .navigationTitle("Paramètres")
            #if os(macOS)
            // Sur macOS, un Form sans style ni taille s'étire sur toute la
            // fenêtre : les libellés partent aux deux bords. On force le style
            // groupé et une taille de feuille lisible.
            .formStyle(.grouped)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 540, idealHeight: 600)
        #endif
    }

    /// Formate un nombre : entier sans décimale, sinon 1 décimale avec virgule.
    private func formatNumber(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(v))
            : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    /// Ligne de réglage d'un facteur de correction : UI pour -30 mg/dL à un palier donné.
    /// Affiche l'estimation de l'IA quand elle existe (≥ 3 corrections observées).
    private func correctionRow(_ label: String, tier: Int, detail: String, value: Binding<Double>) -> some View {
        let estimate = viewModel.correctionEstimates.first { $0.tier == tier }
        return Stepper(value: value, in: 0...10, step: 0.5) {
            HStack {
                Image(systemName: "syringe.fill")
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.subheadline.weight(.medium))
                    if let estimate {
                        Text("\(detail) · IA : \(formatNumber(estimate.unitsPer30)) UI (\(estimate.eventCount) corr.)")
                            .font(.caption2)
                            .foregroundStyle(.purple)
                    } else {
                        Text(detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("\(formatNumber(value.wrappedValue)) UI")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func thresholdRow(
        label: String,
        help: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
                Text(label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Int(value.wrappedValue)) mg/dL")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(help)
                .font(.caption)
                .foregroundStyle(.secondary)
            Slider(value: value, in: range, step: 1)
                .tint(color)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    SettingsView()
        .environmentObject(GlucoseViewModel())
}
