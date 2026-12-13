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
    private let bg = Color(red: 0.07, green: 0.09, blue: 0.12)        // nuit profonde
    private let surface = Color(red: 0.12, green: 0.15, blue: 0.19)   // carte
    private let amber = Color(red: 0.95, green: 0.65, blue: 0.30)     // accent "glucose"
    private let textDim = Color.white.opacity(0.55)

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()

                // Signature : serpent + nom
                VStack(spacing: 16) {
                    Image(systemName: "staroflife.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(amber)
                        .overlay(alignment: .center) {
                            // Le serpent stylisé enroulé (SF Symbol approchant)
                            Image(systemName: "figure.fall")
                                .font(.system(size: 0)) // placeholder invisible
                        }

                    SerpentMark()
                        .stroke(amber, lineWidth: 2.5)
                        .frame(width: 64, height: 64)

                    Text("Glyphius")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)

                    Text("Ta glycémie, en un coup d'œil")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(textDim)
                }

                // Formulaire
                VStack(spacing: 14) {
                    field(
                        icon: "envelope.fill",
                        placeholder: "Email Libre Link Up",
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
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }

                // Bouton de connexion
                Button(action: submit) {
                    HStack {
                        if auth.state == .authenticating {
                            ProgressView()
                                .tint(bg)
                        } else {
                            Text("Se connecter")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(amber)
                    .foregroundStyle(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(!canSubmit || auth.state == .authenticating)
                .opacity(canSubmit ? 1 : 0.5)

                Spacer()

                Text("Tes identifiants sont stockés en sécurité\nuniquement sur cet appareil.")
                    .font(.caption2)
                    .foregroundStyle(textDim)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 16)
        }
    }

    // MARK: - Champ de saisie stylé

    @ViewBuilder
    private func field(
        icon: String,
        placeholder: String,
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
            .foregroundStyle(.white)
            .focused($focusedField, equals: field)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(amber.opacity(focusedField == field ? 0.6 : 0), lineWidth: 1.5)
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
