import SwiftUI

/// Écran de connexion Glyphius.
/// Identité : instrument médical calme — fond nuit, accent ambre, serpent d'Asclépios.
struct LoginView: View {
    @EnvironmentObject private var auth: AuthViewModel

    @State private var email = ""
    @State private var password = ""
    @FocusState private var focusedField: Field?

    private enum Field { case email, password }

    // Palette Glyphius
    private let bg = Theme.bg
    private let surface = Theme.surface
    private let amber = Theme.accent
    private let textDim = Color.white.opacity(0.55)

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(Theme.accentGradient.opacity(0.18))
                            .frame(width: 112, height: 112)
                            .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                        SerpentMark()
                            .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .frame(width: 54, height: 54)
                    }
                    .shadow(color: Theme.accent.opacity(0.35), radius: 28)

                    Text("Glyphius")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Text("Ta glycémie, en un coup d'œil")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(textDim)
                }

                VStack(spacing: 12) {
                    field(
                        icon: "envelope.fill",
                        placeholder: "Email LibreLinkUp",
                        text: $email,
                        isSecure: false,
                        field: .email
                    )
                    .textContentType(.emailAddress)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif

                    field(
                        icon: "lock.fill",
                        placeholder: "Mot de passe",
                        text: $password,
                        isSecure: true,
                        field: .password
                    )
                    .textContentType(.password)
                }

                if let error = auth.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Theme.low)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }

                Button(action: submit) {
                    HStack {
                        if auth.state == .authenticating {
                            ProgressView().tint(bg)
                        } else {
                            Text("Se connecter")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 17)
                    .background(Theme.accentGradient)
                    .foregroundStyle(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Theme.accent.opacity(canSubmit ? 0.35 : 0), radius: 16, y: 6)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit || auth.state == .authenticating)
                .opacity(canSubmit ? 1 : 0.45)

                Spacer()

                Label("Identifiants stockés dans le Trousseau, uniquement sur cet appareil.", systemImage: "lock.shield")
                    .font(.caption2)
                    .foregroundStyle(textDim)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 16)
            .frame(maxWidth: 460)
        }
    }

    // MARK: - Champ de saisie stylé

    @ViewBuilder
    private func field(
        icon: String,
        placeholder: LocalizedStringKey,
        text: Binding<String>,
        isSecure: Bool,
        field: Field
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(amber.opacity(0.8))
                .frame(width: 20)

            Group {
                if isSecure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .textFieldStyle(.plain)
            .foregroundStyle(.white)
            .focused($focusedField, equals: field)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .glassCard(radius: 16)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.accent.opacity(focusedField == field ? 0.7 : 0), lineWidth: 1.5)
        )
    }

    private var canSubmit: Bool {
        !email.isEmpty && !password.isEmpty
    }

    private func submit() {
        focusedField = nil
        Task { await auth.login(email: email, password: password) }
    }
}

/// Tracé vectoriel d'un serpent enroulé — la signature de Glyphius.
struct SerpentMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        // Une sinusoïde verticale évoquant le serpent d'Asclépios
        path.move(to: CGPoint(x: w * 0.5, y: h * 0.05))
        path.addCurve(
            to: CGPoint(x: w * 0.5, y: h * 0.5),
            control1: CGPoint(x: w * 0.95, y: h * 0.2),
            control2: CGPoint(x: w * 0.05, y: h * 0.35)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.5, y: h * 0.95),
            control1: CGPoint(x: w * 0.95, y: h * 0.65),
            control2: CGPoint(x: w * 0.05, y: h * 0.8)
        )
        // Petite tête
        path.move(to: CGPoint(x: w * 0.5, y: h * 0.05))
        path.addEllipse(in: CGRect(x: w * 0.42, y: h * 0.0, width: w * 0.16, height: h * 0.12))
        return path
    }
}

#Preview {
    LoginView()
        .environmentObject(AuthViewModel())
}
