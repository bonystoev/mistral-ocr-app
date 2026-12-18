import Foundation
import Security

/// Ablage des Mistral-API-Keys im macOS-Schlüsselbund (nie im Code/Repo).
enum KeychainStore {
    private static let service = "ai.mistral.MistralOCRApp"
    private static let account = "mistralApiKey"

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) throws {
        let data = key.data(using: .utf8)!
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var query = base
        query[kSecValueData as String] = data
        SecItemDelete(base as CFDictionary) // vorhandenen Eintrag ersetzen
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw AppError.keychainError(status) }
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func hasKey() -> Bool { load() != nil }

    /// Key aus Schlüsselbund oder Umgebung (Fallback).
    static func resolveAPIKey() -> String? {
        if let key = load(), !key.isEmpty { return key }
        if let env = ProcessInfo.processInfo.environment["MISTRAL_API_KEY"], !env.isEmpty { return env }
        return nil
    }
}
