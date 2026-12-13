import SwiftUI
import Foundation

/// Point d'entrée de l'app Glyphius.
/// Universel : compile et tourne nativement sur iOS et macOS.
@main
struct GlyphiusApp: App {
    @StateObject private var auth = AuthViewModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .environmentObject(auth)
                .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .defaultSize(width: 420, height: 760)
        #endif
    }
}

/// Aiguille entre l'écran de login et le dashboard selon l'état d'auth.
struct RootView: View {
    @EnvironmentObject private var auth: AuthViewModel

    var body: some View {
        Group {
            switch auth.state {
            case .loggedIn:
                MainTabView()
            case .authenticating where KeychainStore.hasCredentials:
                // Splash pendant la reconnexion auto
                SplashView()
            default:
                LoginView()
            }
        }
        .animation(.easeInOut, value: auth.state)
        .task {
            await auth.tryAutoLogin()
        }
    }
}

/// Onglets principaux de l'app. Le GlucoseViewModel est partagé entre les
/// onglets pour que le conseil de bolus connaisse la glycémie en temps réel,
/// et le stream survit aux changements d'onglet.
struct MainTabView: View {
    @StateObject private var viewModel = GlucoseViewModel()

    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Glycémie", systemImage: "waveform.path.ecg") }
            TreatmentView()
                .tabItem { Label("Bolus", systemImage: "syringe") }
        }
        .environmentObject(viewModel)
        .task {
            await viewModel.load()
            viewModel.startStreaming()
        }
        .onDisappear { viewModel.stopStreaming() }
    }
}

/// Écran de chargement pendant la reconnexion automatique.
struct SplashView: View {
    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 22) {
                SerpentMark()
                    .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 60, height: 60)
                ProgressView().tint(Theme.accent)
            }
        }
    }
}
