import SwiftUI

/// Écran principal : grosse valeur de glycémie + tendance + insights + historique.
/// Identité Glyphius : fond nuit, accent ambre, cartes en relief doux.
struct DashboardView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var viewModel: GlucoseViewModel
    @ObservedObject private var settings = Settings.shared
    @State private var showSettings = false
    @State private var showMealAnalysis = false

    private let amber = Theme.accent

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let reading = viewModel.current {
                        currentCard(reading)
                    } else if viewModel.isLoading {
                        ProgressView("Chargement…")
                            .tint(amber)
                            .padding(.top, 60)
                    } else {
                        placeholder
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    mealButton

                    if !viewModel.history.isEmpty {
                        sectionCard(title: "Historique", icon: "chart.xyaxis.line") {
                            HistoryChartView(
                                readings: viewModel.history,
                                treatments: viewModel.treatments
                            )
                            .frame(height: 230)
                        }
                    }

                    // Insights de l'IA locale (prévisions ML v2 + patterns)
                    if viewModel.current != nil {
                        sectionCard(title: "Intelligence", icon: "brain.head.profile") {
                            InsightsView(
                                forecasts: viewModel.forecasts,
                                prediction: viewModel.prediction,
                                risk: viewModel.risk,
                                patterns: viewModel.patterns,
                                isPersonalized: !viewModel.trainingSummaries.isEmpty,
                                modelTrainedOn: viewModel.trainingSummaries.map(\.sampleCount).max() ?? 0,
                                daysCovered: viewModel.daysCovered
                            )
                        }
                    }
                }
                .padding()
            }
            .background(AppBackground(glow: heroColor))
            .navigationTitle("Glyphius")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showSettings = true
                        } label: {
                            Label("Paramètres", systemImage: "slider.horizontal.3")
                        }
                        Button(role: .destructive) {
                            Task { await auth.logout() }
                        } label: {
                            Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "person.circle")
                            .foregroundStyle(amber)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showMealAnalysis) {
                MealAnalysisView()
            }
            .refreshable { await viewModel.load() }
        }
    }

    // MARK: - Carte de la lecture courante

    private func currentCard(_ reading: GlucoseReading) -> some View {
        let st = state(for: reading.value)
        let color = st.color
        // Jauge : 40 → 300 mg/dL
        let progress = min(max((reading.value - 40) / 260, 0), 1)
        return VStack(spacing: 18) {
            ZStack {
                Circle()
                    .trim(from: 0.1, to: 0.9)
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.1, to: 0.1 + 0.8 * progress)
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.55), color], center: .center),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                    .shadow(color: color.opacity(0.5), radius: 12)
                    .animation(.spring(duration: 0.8), value: progress)

                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(reading.value))")
                            .font(.system(size: 76, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(reading.trendSymbol)
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                            .foregroundStyle(color)
                    }
                    Text("mg/dL")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textDim)
                }
            }
            .frame(width: 250, height: 250)

            HStack(spacing: 8) {
                Label(st.label, systemImage: st.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(color.opacity(0.14), in: Capsule())
                if let tir = timeInRange {
                    Label("\(tir) % dans la cible", systemImage: "target")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.textDim)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.white.opacity(0.06), in: Capsule())
                }
            }

            Text("Mesuré à \(reading.date.formatted(date: .omitted, time: .shortened))")
                .font(.caption)
                .foregroundStyle(Theme.textDim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .glassCard(radius: 32, tint: color)
    }

    // MARK: - Bouton analyse de repas

    private var mealButton: some View {
        Button {
            showMealAnalysis = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analyser un repas")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Estime les glucides et la dose d'insuline à partir d'une photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .glassCard(radius: 20)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Carte de section

    private func sectionCard<Content: View>(
        title: LocalizedStringKey,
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
        .glassCard(radius: 24)
    }

    private var placeholder: some View {
        VStack(spacing: 12) {
            SerpentMark()
                .stroke(amber.opacity(0.6), lineWidth: 2)
                .frame(width: 48, height: 48)
            Text("Aucune donnée pour l'instant")
                .foregroundStyle(.secondary)
        }
        .padding(.top, 60)
    }

    private func state(for value: Double) -> GlucoseState {
        GlucoseState(value: value, low: settings.low, high: settings.high)
    }

    private var heroColor: Color {
        viewModel.current.map { state(for: $0.value).color } ?? Theme.accent2
    }

    /// Part du temps passée dans la cible sur l'historique chargé.
    private var timeInRange: Int? {
        let v = viewModel.history.map(\.value)
        guard !v.isEmpty else { return nil }
        let n = v.filter { $0 >= settings.low && $0 <= settings.high }.count
        return Int((Double(n) / Double(v.count) * 100).rounded())
    }
}

#Preview {
    DashboardView()
        .environmentObject(AuthViewModel())
        .environmentObject(GlucoseViewModel())
        .preferredColorScheme(.dark)
}
