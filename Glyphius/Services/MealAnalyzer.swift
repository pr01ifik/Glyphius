import Foundation
import Vision
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Un aliment détecté sur la photo, avec sa portion type et ses glucides.
/// La quantité est ajustable par l'utilisateur (une photo ne suffit pas à
/// juger les portions — c'est lui qui affine).
struct MealItem: Identifiable, Sendable {
    let id = UUID()
    let name: String            // nom français
    let portionLabel: String    // ex. "1 assiette (~200 g)"
    let carbsPerPortion: Double // g de glucides pour 1 portion type
    var quantity: Double = 1.0  // multiplicateur ajustable (0.5, 1, 1.5…)
    let confidence: Double      // confiance du classificateur (0–1)

    var carbs: Double { carbsPerPortion * quantity }
}

/// Résultat d'une analyse locale.
struct MealAnalysis: Sendable {
    var items: [MealItem]

    var totalCarbs: Double { items.reduce(0) { $0 + $1.carbs } }

    /// Dose d'insuline rapide suggérée selon la règle réglable dans Paramètres
    /// (par défaut 1,5 UI pour 10 g de glucides), arrondie au demi-UI (pas d'un
    /// stylo à insuline). `unitsPerGramCarb` est fourni par `Settings`.
    func suggestedDose(unitsPerGramCarb: Double) -> Double {
        let raw = totalCarbs * unitsPerGramCarb
        return (raw * 2).rounded() / 2
    }

    /// Confiance globale = meilleure confiance des aliments retenus.
    var confidence: String {
        let best = items.map(\.confidence).max() ?? 0
        if best >= 0.6 { return "haute" }
        if best >= 0.3 { return "moyenne" }
        return "faible"
    }
}

/// Analyse LOCALE d'une photo de repas — aucune donnée ne quitte l'appareil.
///
/// Pipeline :
///   1. Le classificateur d'images intégré d'Apple (Vision, on-device)
///      identifie les aliments présents sur la photo.
///   2. Une base de glucides embarquée (portions types, valeurs Ciqual/USDA)
///      convertit chaque aliment en grammes de glucides.
///   3. L'utilisateur ajuste les quantités — la dose se recalcule en direct.
///
/// ⚠️ ESTIMATION INDICATIVE UNIQUEMENT. À vérifier avant toute injection et
/// à valider avec un diabétologue.
struct MealAnalyzer {

    enum AnalyzerError: LocalizedError {
        case imageProcessing
        case noFoodDetected

        var errorDescription: String? {
            switch self {
            case .imageProcessing:
                return String(localized: "Impossible de lire la photo.")
            case .noFoodDetected:
                return String(localized: "Aucun aliment reconnu sur cette photo. Reprends-la de plus près, bien éclairée, vue du dessus.")
            }
        }
    }

    /// Seuil de confiance minimal pour retenir une détection.
    private static let minConfidence: Double = 0.10
    /// Nombre maximal d'aliments retenus.
    private static let maxItems = 6

    /// Analyse la photo et renvoie les aliments détectés avec leurs glucides.
    static func analyze(imageData: Data) async throws -> MealAnalysis {
        guard let cgImage = Self.cgImage(from: imageData) else {
            throw AnalyzerError.imageProcessing
        }

        // Classification on-device (thread utilitaire : Vision est synchrone)
        let observations: [VNClassificationObservation] = try await Task.detached(priority: .userInitiated) {
            let request = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            return (request.results ?? [])
        }.value

        // Croise les labels Vision avec la base de glucides embarquée.
        // Dédoublonnage : on garde la meilleure confiance par entrée.
        var best: [String: (entry: FoodCarbDatabase.Entry, confidence: Double)] = [:]
        for obs in observations where Double(obs.confidence) >= minConfidence {
            guard let entry = FoodCarbDatabase.match(visionIdentifier: obs.identifier) else { continue }
            let conf = Double(obs.confidence)
            if let existing = best[entry.name], existing.confidence >= conf { continue }
            best[entry.name] = (entry, conf)
        }

        let items = best.values
            .sorted { $0.confidence > $1.confidence }
            .prefix(maxItems)
            .map { match in
                MealItem(
                    name: String(localized: String.LocalizationValue(match.entry.name)),
                    portionLabel: String(localized: String.LocalizationValue(match.entry.portionLabel)),
                    carbsPerPortion: match.entry.carbsPerPortion,
                    confidence: match.confidence
                )
            }

        guard !items.isEmpty else { throw AnalyzerError.noFoodDetected }
        return MealAnalysis(items: Array(items))
    }

    // MARK: - Décodage image multiplateforme

    private static func cgImage(from data: Data) -> CGImage? {
        #if canImport(UIKit)
        return UIImage(data: data)?.cgImage
        #elseif canImport(AppKit)
        guard let ns = NSImage(data: data) else { return nil }
        var rect = CGRect(origin: .zero, size: ns.size)
        return ns.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #else
        return nil
        #endif
    }
}

// MARK: - Base de glucides embarquée

/// Base locale : aliments reconnus par le classificateur Vision → portion type
/// française → glucides (valeurs arrondies, sources Ciqual/USDA).
enum FoodCarbDatabase {

    struct Entry {
        let name: String          // nom français affiché
        let portionLabel: String
        let carbsPerPortion: Double
        let keywords: [String]    // mots-clés à matcher dans les labels Vision (anglais)
    }

    /// Cherche l'entrée correspondant à un identifiant Vision (ex. "pizza",
    /// "french_fries"). Matching souple : sous-chaîne dans les deux sens.
    static func match(visionIdentifier: String) -> Entry? {
        let id = visionIdentifier.lowercased().replacingOccurrences(of: "_", with: " ")
        return entries.first { entry in
            entry.keywords.contains { keyword in
                id == keyword || id.contains(keyword) || keyword.contains(id)
            }
        }
    }

    static let entries: [Entry] = [
        // — Féculents & plats —
        Entry(name: "Pâtes", portionLabel: "1 assiette (~200 g cuites)", carbsPerPortion: 50,
              keywords: ["pasta", "spaghetti", "noodle", "macaroni", "lasagna", "ravioli"]),
        Entry(name: "Riz", portionLabel: "1 assiette (~180 g cuit)", carbsPerPortion: 50,
              keywords: ["rice", "risotto", "paella", "fried rice"]),
        Entry(name: "Frites", portionLabel: "1 portion (~150 g)", carbsPerPortion: 45,
              keywords: ["french fries", "fries", "chips"]),
        Entry(name: "Pommes de terre", portionLabel: "2 moyennes (~200 g)", carbsPerPortion: 34,
              keywords: ["potato", "mashed potato", "baked potato"]),
        Entry(name: "Purée", portionLabel: "1 portion (~200 g)", carbsPerPortion: 30,
              keywords: ["mash", "puree"]),
        Entry(name: "Pain", portionLabel: "1/4 baguette (~60 g)", carbsPerPortion: 33,
              keywords: ["bread", "baguette", "toast", "bun", "roll", "loaf"]),
        Entry(name: "Pizza", portionLabel: "1/2 pizza (~200 g)", carbsPerPortion: 55,
              keywords: ["pizza"]),
        Entry(name: "Burger", portionLabel: "1 burger", carbsPerPortion: 35,
              keywords: ["hamburger", "burger", "cheeseburger"]),
        Entry(name: "Sandwich", portionLabel: "1 sandwich", carbsPerPortion: 45,
              keywords: ["sandwich", "panini", "wrap", "burrito", "taco", "kebab"]),
        Entry(name: "Hot-dog", portionLabel: "1 hot-dog", carbsPerPortion: 25,
              keywords: ["hot dog", "hotdog"]),
        Entry(name: "Sushi", portionLabel: "8 pièces", carbsPerPortion: 45,
              keywords: ["sushi", "maki", "sashimi"]),
        Entry(name: "Couscous / semoule", portionLabel: "1 assiette (~200 g)", carbsPerPortion: 46,
              keywords: ["couscous", "semolina", "quinoa", "bulgur"]),
        Entry(name: "Légumes secs", portionLabel: "1 assiette (~200 g)", carbsPerPortion: 32,
              keywords: ["lentil", "bean", "chickpea", "hummus"]),
        Entry(name: "Soupe", portionLabel: "1 bol (~300 ml)", carbsPerPortion: 15,
              keywords: ["soup", "stew", "broth", "ramen", "pho"]),
        Entry(name: "Maïs", portionLabel: "1 épi ou 1/2 boîte", carbsPerPortion: 20,
              keywords: ["corn", "popcorn"]),

        // — Petit-déjeuner & viennoiseries —
        Entry(name: "Croissant", portionLabel: "1 croissant", carbsPerPortion: 26,
              keywords: ["croissant", "pastry", "danish"]),
        Entry(name: "Pain au chocolat", portionLabel: "1 pièce", carbsPerPortion: 29,
              keywords: ["chocolate croissant", "pain au chocolat"]),
        Entry(name: "Céréales", portionLabel: "1 bol (~40 g + lait)", carbsPerPortion: 35,
              keywords: ["cereal", "muesli", "granola", "oatmeal", "porridge"]),
        Entry(name: "Pancakes", portionLabel: "2 pancakes", carbsPerPortion: 30,
              keywords: ["pancake", "crepe"]),
        Entry(name: "Gaufre", portionLabel: "1 gaufre", carbsPerPortion: 25,
              keywords: ["waffle"]),
        Entry(name: "Bagel", portionLabel: "1 bagel", carbsPerPortion: 48,
              keywords: ["bagel"]),
        Entry(name: "Brioche / muffin", portionLabel: "1 pièce", carbsPerPortion: 30,
              keywords: ["muffin", "brioche", "doughnut", "donut"]),

        // — Desserts & sucré —
        Entry(name: "Gâteau", portionLabel: "1 part (~80 g)", carbsPerPortion: 40,
              keywords: ["cake", "cheesecake", "brownie", "tart", "pie"]),
        Entry(name: "Cookie / biscuit", portionLabel: "2 biscuits", carbsPerPortion: 20,
              keywords: ["cookie", "biscuit", "macaron", "macaroon"]),
        Entry(name: "Glace", portionLabel: "2 boules", carbsPerPortion: 25,
              keywords: ["ice cream", "sorbet", "gelato", "sundae"]),
        Entry(name: "Chocolat", portionLabel: "4 carrés (~20 g)", carbsPerPortion: 11,
              keywords: ["chocolate", "candy", "praline"]),
        Entry(name: "Confiserie", portionLabel: "1 poignée (~30 g)", carbsPerPortion: 25,
              keywords: ["gummy", "sweet", "confection", "marshmallow", "lollipop"]),
        Entry(name: "Yaourt", portionLabel: "1 pot (125 g)", carbsPerPortion: 6,
              keywords: ["yogurt", "yoghurt"]),
        Entry(name: "Compote", portionLabel: "1 pot (100 g)", carbsPerPortion: 12,
              keywords: ["applesauce", "compote"]),

        // — Fruits —
        Entry(name: "Banane", portionLabel: "1 banane", carbsPerPortion: 23,
              keywords: ["banana"]),
        Entry(name: "Pomme", portionLabel: "1 pomme", carbsPerPortion: 19,
              keywords: ["apple"]),
        Entry(name: "Orange", portionLabel: "1 orange", carbsPerPortion: 14,
              keywords: ["orange", "clementine", "tangerine", "mandarin"]),
        Entry(name: "Raisin", portionLabel: "1 petite grappe (~100 g)", carbsPerPortion: 16,
              keywords: ["grape"]),
        Entry(name: "Fraises", portionLabel: "1 bol (~150 g)", carbsPerPortion: 9,
              keywords: ["strawberry", "raspberry", "blueberry", "berry", "blackberry"]),
        Entry(name: "Pastèque / melon", portionLabel: "1 tranche (~200 g)", carbsPerPortion: 15,
              keywords: ["watermelon", "melon", "cantaloupe"]),
        Entry(name: "Ananas", portionLabel: "2 tranches (~150 g)", carbsPerPortion: 17,
              keywords: ["pineapple"]),
        Entry(name: "Mangue", portionLabel: "1/2 mangue", carbsPerPortion: 17,
              keywords: ["mango", "papaya"]),
        Entry(name: "Pêche / poire", portionLabel: "1 fruit", carbsPerPortion: 14,
              keywords: ["peach", "pear", "apricot", "plum", "nectarine"]),
        Entry(name: "Cerises", portionLabel: "1 poignée (~100 g)", carbsPerPortion: 14,
              keywords: ["cherry"]),
        Entry(name: "Kiwi", portionLabel: "2 kiwis", carbsPerPortion: 16,
              keywords: ["kiwi"]),
        Entry(name: "Fruits secs", portionLabel: "1 poignée (~30 g)", carbsPerPortion: 20,
              keywords: ["raisin", "dried fruit", "date", "fig"]),

        // — Peu ou pas de glucides (affichés pour transparence) —
        Entry(name: "Salade / légumes verts", portionLabel: "1 assiette", carbsPerPortion: 5,
              keywords: ["salad", "lettuce", "spinach", "cucumber", "zucchini",
                         "broccoli", "cauliflower", "asparagus", "green bean", "cabbage"]),
        Entry(name: "Tomates", portionLabel: "1 tomate ou 10 cerises", carbsPerPortion: 4,
              keywords: ["tomato"]),
        Entry(name: "Carottes", portionLabel: "1 carotte ou 1 bol râpées", carbsPerPortion: 7,
              keywords: ["carrot"]),
        Entry(name: "Avocat", portionLabel: "1/2 avocat", carbsPerPortion: 2,
              keywords: ["avocado", "guacamole"]),
        Entry(name: "Champignons", portionLabel: "1 poêlée", carbsPerPortion: 3,
              keywords: ["mushroom"]),
        Entry(name: "Viande", portionLabel: "1 portion", carbsPerPortion: 0,
              keywords: ["steak", "meat", "beef", "pork", "lamb", "chicken",
                         "turkey", "duck", "bacon", "ham", "sausage", "ribs"]),
        Entry(name: "Poisson / fruits de mer", portionLabel: "1 portion", carbsPerPortion: 0,
              keywords: ["fish", "salmon", "tuna", "shrimp", "prawn", "lobster",
                         "crab", "oyster", "mussel", "squid", "seafood"]),
        Entry(name: "Œufs", portionLabel: "2 œufs", carbsPerPortion: 1,
              keywords: ["egg", "omelet", "omelette", "scrambled egg"]),
        Entry(name: "Fromage", portionLabel: "1 part (~30 g)", carbsPerPortion: 1,
              keywords: ["cheese"]),
        Entry(name: "Noix / amandes", portionLabel: "1 poignée (~30 g)", carbsPerPortion: 5,
              keywords: ["nut", "almond", "walnut", "cashew", "peanut", "pistachio"]),

        // — Boissons —
        Entry(name: "Jus de fruits", portionLabel: "1 verre (200 ml)", carbsPerPortion: 20,
              keywords: ["juice", "orange juice", "smoothie"]),
        Entry(name: "Soda", portionLabel: "1 canette (330 ml)", carbsPerPortion: 35,
              keywords: ["soda", "cola", "soft drink", "lemonade"]),
        Entry(name: "Lait", portionLabel: "1 verre (200 ml)", carbsPerPortion: 10,
              keywords: ["milk", "milkshake", "hot chocolate", "cocoa"]),
        Entry(name: "Bière", portionLabel: "1 demi (250 ml)", carbsPerPortion: 9,
              keywords: ["beer"]),
        Entry(name: "Café / thé", portionLabel: "1 tasse (sans sucre)", carbsPerPortion: 0,
              keywords: ["coffee", "espresso", "cappuccino", "latte", "tea"]),
    ]
}
