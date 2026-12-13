import Foundation
import Security

/// Stockage sécurisé des identifiants dans le Keychain iOS/macOS.
/// Les identifiants ne sont jamais en clair dans UserDefaults ou un fichier.
enum KeychainStore {
    private static let service = "com.glyphius.credentials"
    private static let account = "librelinkup"

    /// Sauvegarde email + mot de passe (encodés en JSON).
    static func save(email: String, password: String) {
        print("KeychainStore: Tentative de sauvegarde des identifiants.")
        let credentials = ["email": email, "password": password]
        guard let data = try? JSONEncoder().encode(credentials) else {
            print("KeychainStore: Échec de l'encodage JSON.")
            return 
        }

        // Supprime l'ancienne entrée avant d'écrire la nouvelle
        delete()
        print("KeychainStore: Ancienne entrée supprimée.")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            // Accessible seulement quand l'appareil est déverrouillé
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            print("KeychainStore: Sauvegarde réussie. Status code: \(status)")
        } else {
            print("KeychainStore: Échec de la sauvegarde. Status code: \(status)")
        }
    }

    /// Récupère les identifiants stockés, si présents.
    static func load() -> (email: String, password: String)? {
        print("KeychainStore: Tentative de chargement des identifiants.")
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess else {
            if status != errSecItemNotFound {
                 print("KeychainStore: Échec de la récupération. Status code non attendu: \(status)")
            } else {
                 print("KeychainStore: Item introuvable (NotFound).")
            }
            return nil
        }

        guard let data = result as? Data else {
            print("KeychainStore: Récupéré, mais le résultat n'est pas de type Data.")
            return nil
        }

        do {
            let credentials = try JSONDecoder().decode([String: String].self, from: data)
            print("KeychainStore: Données décodées avec succès.")
            guard let email = credentials["email"], let password = credentials["password"] else {
                print("KeychainStore: Clés 'email' ou 'password' manquantes dans les données.")
                return nil
            }
            return (email, password)
        } catch {
            print("KeychainStore: Échec du décodage JSON. Erreur: \(error)")
            return nil
        }
    }

    /// Efface les identifiants (déconnexion).
    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess {
            print("KeychainStore: Suppression réussie.")
        } else if status != errSecItemNotFound {
             print("KeychainStore: Échec de la suppression. Status code: \(status)")
        } else {
             print("KeychainStore: Rien à supprimer (NotFound).")
        }
    }

    /// Indique si des identifiants sont déjà stockés.
    static var hasCredentials: Bool {
        return load() != nil
    }
}
