import SwiftUI
import PhotosUI

/// Analyse d'un repas en photo — 100 % locale (Vision d'Apple, rien ne quitte
/// l'appareil). L'IA reconnaît les aliments, la base embarquée estime les
/// glucides par portion type, et l'utilisateur ajuste les quantités :
/// la dose (1,5 UI / 10 g de glucides) se recalcule en direct.
///
/// ⚠️ Estimation indicative — à vérifier systématiquement avant toute injection.
struct MealAnalysisView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = Settings.shared

    @State private var pickerItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var isAnalyzing = false
    @State private var analysis: MealAnalysis?
    @State private var errorMessage: String?
    #if os(iOS)
    @State private var showCamera = false
    #endif

    private let bg = Color(red: 0.07, green: 0.09, blue: 0.12)
    private let surface = Color(red: 0.12, green: 0.15, blue: 0.19)
    private let amber = Color(red: 0.95, green: 0.65, blue: 0.30)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    photoSection
                    if isAnalyzing {
                        analyzingCard
                    } else if analysis != nil {
                        resultCard
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    disclaimer
                }
                .padding()
            }
            .background(bg.ignoresSafeArea())
            .navigationTitle("Analyser un repas")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showCamera) {
                CameraCaptureView { data in
                    imageData = data
                    analysis = nil
                    errorMessage = nil
                    Task { await runAnalysis() }
                }
                .ignoresSafeArea()
            }
            #endif
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        imageData = data
                        analysis = nil
                        errorMessage = nil
                        await runAnalysis()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Photo

    private var photoSection: some View {
        VStack(spacing: 14) {
            if let imageData, let image = platformImage(from: imageData) {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(amber.opacity(0.3), lineWidth: 1)
                    )
            } else {
                RoundedRectangle(cornerRadius: 20)
                    .fill(surface)
                    .frame(height: 220)
                    .overlay(
                        VStack(spacing: 10) {
                            Image(systemName: "fork.knife.circle")
                                .font(.system(size: 44))
                                .foregroundStyle(amber.opacity(0.7))
                            Text("Photographie ton assiette\n(vue du dessus, bien éclairée)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    )
            }

            HStack(spacing: 12) {
                #if os(iOS)
                // Toujours visible : c'est l'action principale. Si la caméra
                // n'existe pas (simulateur), on l'explique au lieu de masquer.
                Button {
                    if CameraCaptureView.isAvailable {
                        showCamera = true
                    } else {
                        errorMessage = "Caméra indisponible sur cet appareil (simulateur ?). Utilise la photothèque."
                    }
                } label: {
                    Label("Prendre une photo", systemImage: "camera.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .background(amber)
                .foregroundStyle(bg)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                #endif

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Photothèque", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .background(surface)
                .foregroundStyle(amber)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11))
                Text("Analyse 100 % locale — la photo ne quitte jamais ton appareil.")
                    .font(.caption2)
            }
            .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Analyse

    private func runAnalysis() async {
        guard let imageData else { return }
        isAnalyzing = true
        errorMessage = nil
        do {
            analysis = try await MealAnalyzer.analyze(imageData: imageData)
        } catch {
            errorMessage = error.localizedDescription
        }
        isAnalyzing = false
    }

    private var analyzingCard: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(amber)
            Text("Reconnaissance des aliments…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - Résultat (quantités ajustables → recalcul en direct)

    @ViewBuilder
    private var resultCard: some View {
        if let current = analysis {
            VStack(alignment: .leading, spacing: 16) {
                // Total glucides + dose (recalculés à chaque ajustement)
                HStack(spacing: 12) {
                    metricTile(
                        value: "\(Int(current.totalCarbs.rounded()))",
                        unit: "g de glucides",
                        icon: "carrot.fill",
                        color: amber
                    )
                    metricTile(
                        value: String(format: "%.1f", current.suggestedDose(unitsPerGramCarb: settings.unitsPerGramCarb)),
                        unit: "UI d'insuline rapide",
                        icon: "syringe.fill",
                        color: .cyan
                    )
                }

                Text("Règle : \(formattedRatio) — arrondie au demi-UI. Modifiable dans Paramètres.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                HStack(spacing: 6) {
                    Image(systemName: confidenceIcon(current.confidence))
                    Text("Confiance de la reconnaissance : \(current.confidence)")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(confidenceColor(current.confidence))

                Divider().overlay(Color.white.opacity(0.1))

                // Aliments détectés — quantités ajustables
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ajuste les quantités")
                        .font(.headline)
                    Text("La photo ne suffit pas à juger les portions : corrige-les, la dose se met à jour.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach($analysis.unwrappedItems) { $item in
                    itemRow($item)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }

    private func itemRow(_ item: Binding<MealItem>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.wrappedValue.name)
                        .font(.subheadline.weight(.medium))
                    Text(item.wrappedValue.portionLabel)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text("\(Int(item.wrappedValue.carbs.rounded())) g")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(item.wrappedValue.quantity > 0 ? amber : .secondary)
            }
            Stepper(value: item.quantity, in: 0...4, step: 0.5) {
                Text(quantityLabel(item.wrappedValue.quantity))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// Règle de calcul formatée pour l'affichage (ex. "1,5 UI pour 10 g").
    private var formattedRatio: String {
        let units = formatNumber(settings.insulinUnits)
        let carbs = formatNumber(settings.insulinCarbs)
        return "\(units) UI pour \(carbs) g de glucides"
    }

    private func formatNumber(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(v))
            : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    private func quantityLabel(_ q: Double) -> String {
        if q == 0 { return "Pas dans l'assiette" }
        let formatted = q.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(q))
            : String(format: "%.1f", q)
        return "× \(formatted) portion\(q > 1 ? "s" : "")"
    }

    private func metricTile(value: String, unit: String, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .foregroundStyle(color)
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func confidenceIcon(_ c: String) -> String {
        switch c {
        case "haute":   return "checkmark.seal.fill"
        case "moyenne": return "questionmark.circle.fill"
        default:        return "exclamationmark.triangle.fill"
        }
    }

    private func confidenceColor(_ c: String) -> Color {
        switch c {
        case "haute":   return .green
        case "moyenne": return .yellow
        default:        return .orange
        }
    }

    private var disclaimer: some View {
        Text("⚠️ Estimation indicative — la reconnaissance et les portions types peuvent se tromper. Vérifie les aliments détectés, ajuste les quantités, et valide ta règle de calcul avec ton diabétologue avant toute injection.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }

    private func platformImage(from data: Data) -> Image? {
        #if canImport(UIKit)
        guard let ui = UIImage(data: data) else { return nil }
        return Image(uiImage: ui)
        #elseif canImport(AppKit)
        guard let ns = NSImage(data: data) else { return nil }
        return Image(nsImage: ns)
        #else
        return nil
        #endif
    }
}

/// Binding pratique vers les items d'une MealAnalysis optionnelle déjà déballée.
private extension Binding where Value == MealAnalysis? {
    var unwrappedItems: Binding<[MealItem]> {
        Binding<[MealItem]>(
            get: { self.wrappedValue?.items ?? [] },
            set: { self.wrappedValue?.items = $0 }
        )
    }
}

#if os(iOS)
/// Capture caméra native (UIImagePickerController) pour photographier l'assiette.
struct CameraCaptureView: UIViewControllerRepresentable {
    let onCapture: (Data) -> Void

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (Data) -> Void
        init(onCapture: @escaping (Data) -> Void) { self.onCapture = onCapture }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            if let image = info[.originalImage] as? UIImage,
               let data = image.jpegData(compressionQuality: 0.9) {
                onCapture(data)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}
#endif

#Preview {
    MealAnalysisView()
}
