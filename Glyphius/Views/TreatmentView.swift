import SwiftUI

/// Onglet "Bolus" : conseil de dose de l'IA interne + journal insuline/glucides.
/// Même identité visuelle que le dashboard : fond nuit, accent ambre.
struct TreatmentView: View {
    @EnvironmentObject private var viewModel: GlucoseViewModel
    @ObservedObject private var settings = Settings.shared
    @State private var showAddSheet = false

    /// Journal partagé (affiché aussi sur le graphe, utilisé par le ML).
    private var entries: [TreatmentEntry] { viewModel.treatments }

    // Palette Glyphius (alignée sur DashboardView)
    private let bg = Color(red: 0.07, green: 0.09, blue: 0.12)
    private let bgTop = Color(red: 0.10, green: 0.12, blue: 0.17)
    private let surface = Color(red: 0.12, green: 0.15, blue: 0.19)
    private let amber = Color(red: 0.95, green: 0.65, blue: 0.30)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let reading = viewModel.current {
                        sectionCard(title: "Conseil de dose", icon: "brain.head.profile") {
                            adviceContent(for: reading)
                        }
                    } else {
                        sectionCard(title: "Conseil de dose", icon: "brain.head.profile") {
                            Text("En attente d'une mesure de glycémie…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    addButton

                    sectionCard(title: "Journal", icon: "list.bullet.rectangle") {
                        if entries.isEmpty {
                            Text("Aucune entrée. Ajoute tes injections d'insuline et tes glucides.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(entries) { entry in
                                    entryRow(entry)
                                    if entry.id != entries.last?.id {
                                        Divider().overlay(Color.white.opacity(0.06))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(
                LinearGradient(colors: [bgTop, bg], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .navigationTitle("Bolus")
            .sheet(isPresented: $showAddSheet) {
                AddTreatmentSheet { entry in
                    Task { await viewModel.addTreatment(entry) }
                }
            }
        }
    }

    // MARK: - Conseil de dose

    @ViewBuilder
    private func adviceContent(for reading: GlucoseReading) -> some View {
        let advice = BolusAdvisor.advise(currentBG: reading.value, entries: entries)

        VStack(alignment: .leading, spacing: 14) {
            // Glycémie de départ + palier actif
            HStack {
                Text("\(Int(advice.currentBG)) mg/dL")
                    .font(.title3.weight(.bold).monospacedDigit())
                Spacer()
                Text("Palier \(BolusAdvisor.tierLabel(at: advice.currentBG))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(amber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(amber.opacity(0.12), in: Capsule())
            }

            // Ligne phare : combien d'UI pour baisser de 30 mg/dL maintenant
            adviceRow(
                icon: "arrow.down.circle.fill",
                color: .cyan,
                label: "Pour baisser de 30 mg/dL",
                value: "\(fmt(advice.stepUnits)) UI"
            )

            if advice.correctionUnits > 0 {
                adviceRow(
                    icon: "target",
                    color: .green,
                    label: "Correction complète → \(Int(settings.correctionTarget)) mg/dL",
                    value: "\(fmt(advice.correctionUnits)) UI"
                )
            } else {
                Label("Glycémie dans la cible — pas de correction nécessaire.", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
            }

            // Glucides mangés en même temps (fenêtre de 45 min)
            if advice.mealCarbs > 0 {
                adviceRow(
                    icon: "carrot.fill",
                    color: .orange,
                    label: "Repas en cours (\(fmt(advice.mealCarbs)) g de glucides)",
                    value: "+ \(fmt(advice.mealUnits)) UI"
                )
            }

            if advice.correctionUnits > 0 || advice.mealUnits > 0 {
                Divider().overlay(Color.white.opacity(0.08))
                HStack {
                    Text("Dose totale suggérée")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(fmt(advice.totalUnits)) UI")
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(amber)
                }
            }

            // Garde-fou : insuline rapide déjà injectée récemment
            if let rapid = advice.recentRapid, let units = rapid.insulinUnits {
                Label(
                    "Rapide déjà injectée il y a \(minutesAgo(rapid.date)) min (\(fmt(units)) UI) — attention au cumul de doses.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(.red)
            }

            Text("Suggestion indicative calculée en local — elle ne remplace pas l'avis de ton diabétologue.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func adviceRow(icon: String, color: Color, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(color)
                .frame(width: 22)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    // MARK: - Bouton d'ajout

    private var addButton: some View {
        Button {
            showAddSheet = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(amber)
                Text("Ajouter insuline ou glucides")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(amber.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Ligne du journal

    private func entryRow(_ entry: TreatmentEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entryIcon(entry))
                .font(.system(size: 16))
                .foregroundStyle(entryColor(entry))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(entryTitle(entry))
                    .font(.subheadline.weight(.medium))
                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Button {
                Task { await viewModel.deleteTreatment(id: entry.id) }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    private func entryTitle(_ entry: TreatmentEntry) -> String {
        switch entry.kind {
        case .insulin:
            let units = fmt(entry.insulinUnits ?? 0)
            let type = entry.insulinType?.label ?? "—"
            return "\(units) UI · \(type)"
        case .carbs:
            return "\(fmt(entry.carbsGrams ?? 0)) g de glucides"
        }
    }

    private func entryIcon(_ entry: TreatmentEntry) -> String {
        switch entry.kind {
        case .insulin: return "syringe.fill"
        case .carbs:   return "carrot.fill"
        }
    }

    private func entryColor(_ entry: TreatmentEntry) -> Color {
        switch entry.kind {
        case .insulin:
            switch entry.insulinType {
            case .rapide: return .cyan
            case .lente:  return .purple
            case .mixte:  return .teal
            default:      return .gray
            }
        case .carbs:
            return .orange
        }
    }

    // MARK: - Carte de section (même style que le dashboard)

    private func sectionCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(amber)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .kerning(0.8)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - Helpers

    /// Entier sans décimale, sinon 1 décimale avec virgule.
    private func fmt(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(v))
            : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    private func minutesAgo(_ date: Date) -> Int {
        max(0, Int(Date.now.timeIntervalSince(date) / 60))
    }
}

// MARK: - Feuille d'ajout d'une entrée

/// Saisie manuelle d'une injection d'insuline ou d'une prise de glucides.
/// La date est modifiable pour antidater une entrée oubliée.
struct AddTreatmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (TreatmentEntry) -> Void

    @State private var kind: TreatmentEntry.Kind = .insulin
    @State private var insulinType: InsulinType = .rapide
    @State private var units: Double = 2
    @State private var grams: Double = 30
    @State private var date: Date = .now

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type d'entrée", selection: $kind) {
                        Text("Insuline").tag(TreatmentEntry.Kind.insulin)
                        Text("Glucides").tag(TreatmentEntry.Kind.carbs)
                    }
                    .pickerStyle(.segmented)
                }

                if kind == .insulin {
                    Section("Injection") {
                        Picker("Type d'insuline", selection: $insulinType) {
                            ForEach(InsulinType.allCases) { type in
                                Label(type.label, systemImage: type.icon).tag(type)
                            }
                        }
                        Stepper(value: $units, in: 0.5...60, step: 0.5) {
                            HStack {
                                Image(systemName: "syringe.fill")
                                    .foregroundStyle(.cyan)
                                Text("Dose")
                                Spacer()
                                Text("\(fmt(units)) UI")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Section("Repas") {
                        Stepper(value: $grams, in: 5...300, step: 5) {
                            HStack {
                                Image(systemName: "carrot.fill")
                                    .foregroundStyle(.orange)
                                Text("Glucides")
                                Spacer()
                                Text("\(fmt(grams)) g")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    DatePicker("Heure", selection: $date, in: ...Date.now)
                }
            }
            .navigationTitle(kind == .insulin ? "Insuline" : "Glucides")
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let entry: TreatmentEntry = kind == .insulin
                            ? .insulin(units, type: insulinType, at: date)
                            : .carbs(grams, at: date)
                        onSave(entry)
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 460, idealHeight: 520)
        #endif
    }

    private func fmt(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(v))
            : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
}

#Preview {
    TreatmentView()
        .environmentObject(GlucoseViewModel())
        .preferredColorScheme(.dark)
}
