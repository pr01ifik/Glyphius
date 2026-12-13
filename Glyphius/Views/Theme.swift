import SwiftUI

/// Design system Glyphius : palette, fond, cartes et états glycémiques.
enum Theme {
    static let bg        = Color(red: 0.035, green: 0.043, blue: 0.086)
    static let bgTop     = Color(red: 0.075, green: 0.090, blue: 0.180)
    static let surface   = Color.white.opacity(0.06)
    static let stroke    = Color.white.opacity(0.09)
    static let accent    = Color(red: 0.30, green: 0.86, blue: 0.80)   // menthe
    static let accent2   = Color(red: 0.42, green: 0.55, blue: 1.00)   // indigo clair
    static let textDim   = Color.white.opacity(0.55)

    static let low  = Color(red: 1.00, green: 0.36, blue: 0.40)
    static let ok   = Color(red: 0.30, green: 0.88, blue: 0.58)
    static let high = Color(red: 1.00, green: 0.70, blue: 0.28)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Situation de la glycémie par rapport aux seuils réglés.
enum GlucoseState {
    case low, inRange, high

    init(value: Double, low: Double, high: Double) {
        self = value < low ? .low : (value > high ? .high : .inRange)
    }

    var color: Color {
        switch self {
        case .low: return Theme.low
        case .inRange: return Theme.ok
        case .high: return Theme.high
        }
    }

    var label: String {
        switch self {
        case .low: return String(localized: "Trop bas")
        case .inRange: return String(localized: "Dans la cible")
        case .high: return String(localized: "Trop haut")
        }
    }

    var icon: String {
        switch self {
        case .low: return "arrow.down.circle.fill"
        case .inRange: return "checkmark.circle.fill"
        case .high: return "arrow.up.circle.fill"
        }
    }
}

/// Fond : dégradé nuit + halo coloré selon l'état.
struct AppBackground: View {
    var glow: Color = Theme.accent2

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bg], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(glow.opacity(0.22))
                .frame(width: 380, height: 380)
                .blur(radius: 90)
                .offset(x: 110, y: -260)
            Circle()
                .fill(Theme.accent.opacity(0.10))
                .frame(width: 320, height: 320)
                .blur(radius: 100)
                .offset(x: -140, y: 300)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: glow)
    }
}

extension View {
    /// Carte « verre » : fond translucide, bord fin, coins continus.
    func glassCard(radius: CGFloat = 24, tint: Color? = nil) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [(tint ?? .white).opacity(tint == nil ? 0.04 : 0.20),
                                             (tint ?? .white).opacity(tint == nil ? 0.0 : 0.04)],
                                    startPoint: .top, endPoint: .bottom)
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(tint?.opacity(0.35) ?? Theme.stroke, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
