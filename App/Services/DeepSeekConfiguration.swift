import Foundation
import Security

enum DeepSeekConfiguration {
    struct ModelOption: Identifiable {
        let id: String
        let title: String
    }

    static let defaultModel = "deepseek-flash"
    static let availableModels: [ModelOption] = [
        ModelOption(id: "deepseek-flash", title: "deepseek-flash（更快）"),
        ModelOption(id: "deepseek-v4-pro", title: "deepseek-v4-pro（更强）")
    ]

    private static let keychainService = "com.burness.wristnote.deepseek"
    private static let keychainAccount = "api-key"
    private static let modelDefaultsKey = "deepSeekModel"

    static var apiKey: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static var hasAPIKey: Bool {
        apiKey != nil
    }

    @discardableResult
    static func saveAPIKey(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        let updates: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] =
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: modelDefaultsKey)
        return availableModels.contains(where: { $0.id == stored }) ? stored! : defaultModel
    }

    #if DEBUG
    /// Debug-only hook for local device testing; the key is saved to the
    /// Keychain and is never written to logs or source control.
    static func applyDebugLaunchArgumentsIfPresent() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-clearDeepSeekAPIKey") {
            deleteAPIKey()
            print("WristNoteSync: cleared Debug DeepSeek API key")
            return
        }
        guard let index = arguments.firstIndex(of: "-deepSeekAPIKey"),
              arguments.indices.contains(index + 1) else { return }
        if saveAPIKey(arguments[index + 1]) {
            print("WristNoteSync: applied Debug DeepSeek API key")
        }
    }
    #endif
}
