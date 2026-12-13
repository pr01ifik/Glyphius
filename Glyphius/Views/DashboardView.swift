import SwiftUI

/// Écran principal : grosse valeur de glycémie + tendance + insights + historique.
/// Identité Glyphius : fond nuit, accent ambre, cartes en relief doux.
struct DashboardView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var viewModel: GlucoseViewModel
    @ObservedObject private var settings = Settings.shared
    @State private var showSettings = false
    @State private var showMealAnalysis = false

    // Palette Glyphius (alignée sur LoginView)
    private let bg = Color(red: 0.07, green: 0.09, blue: 0.12)
    private let bgTop = Color(red: 0.10, green: 0.12, blue: 0.17)
    private let surface = Color(red: 0.12, green: 0.15, blue: 0.19)
    private let amber = Color(red: 0.95, green: 0.65, blue: 0.30)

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
            .background(
                LinearGradient(colors: [bgTop, bg], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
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
        let color = color(for: reading.value)
        return VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(Int(reading.value))")
                    .font(.system(size: 82, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Text(reading.trendSymbol)
                    .font(.system(size: 48, weight: .medium))
            }
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.35), radius: 18)

            Text("mg/dL")
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text("Mesuré à \(reading.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .background(
            RoundedRectangle(cornerRadius: 26)
                .fill(surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 26)
                        .fill(
                            RadialGradient(
                                colors: [color.opacity(0.14), .clear],
                                center: .center, startRadius: 10, endRadius: 220
                            )
                        )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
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
                    Text("Estimer la quantité de glucides et la dose d'insuline nécessaire à ton repas")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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

    // MARK: - Carte de section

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

    /// Couleur selon les seuils réglables.
    private func color(for value: Double) -> Color {
        if value < settings.low { return .red }
        if value > settings.high { return .orange }
        return .green
    }
}

#Preview {
    DashboardView()
        .environmentObject(AuthViewModel())
        .environmentObject(GlucoseViewModel())
        .preferredColorScheme(.dark)
}
