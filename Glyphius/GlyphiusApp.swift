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
    private let bg = Color(red: 0.07, green: 0.09, blue: 0.12)
    private let amber = Color(red: 0.95, green: 0.65, blue: 0.30)

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            VStack(spacing: 20) {
                SerpentMark()
                    .stroke(amber, lineWidth: 2.5)
                    .frame(width: 56, height: 56)
                ProgressView()
                    .tint(amber)
            }
        }
    }
}
