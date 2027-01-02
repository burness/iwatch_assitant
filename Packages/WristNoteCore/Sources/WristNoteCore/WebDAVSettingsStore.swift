import Foundation
import Security

public enum WebDAVSettingsError: Error, LocalizedError {
    case invalidURL
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "请填写有效的 WebDAV 地址（https，或局域网 http）、用户名和密码。"
        case .keychain(let status):
            return "无法写入钥匙串（\(status)）。"
        }
    }
}

/// Local settings for the WebDAV provider. iPhone and Watch each keep their
/// own credentials; they are intentionally not synced through iCloud.
public enum WebDAVSettingsStore {
    /// QNAP WebDAV Server discovered on the local NAS (HTTP port 5007).
    public static let defaultBaseURL = URL(string: "http://192.168.31.48:5007/Public/")!

    private static let service = "com.burness.wristnote.webdav"
    private static let urlKey = "wristnote.webdav.url"
    private static let usernameKey = "wristnote.webdav.username"
    private static let passwordAccount = "webdav.password"

    public static func loadConfiguration() -> WebDAVConfiguration? {
        let defaults = UserDefaults.standard
        guard let urlString = defaults.string(forKey: urlKey),
              let url = URL(string: urlString),
              let username = defaults.string(forKey: usernameKey),
              !username.isEmpty,
              let password = keychainValue(account: passwordAccount),
              !password.isEmpty
        else { return nil }
        return WebDAVConfiguration(baseURL: url, username: username, password: password)
    }

    public static func save(urlString: String, username: String, password: String) throws {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL),
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty,
              scheme == "https" || (scheme == "http" && isLocalNetworkHost(host)),
              !username.isEmpty,
              !password.isEmpty
        else { throw WebDAVSettingsError.invalidURL }
        let defaults = UserDefaults.standard
        defaults.set(trimmedURL, forKey: urlKey)
        defaults.set(username, forKey: usernameKey)
        try setKeychainValue(password, account: passwordAccount)
    }

    public static func clear() {
        UserDefaults.standard.removeObject(forKey: urlKey)
        UserDefaults.standard.removeObject(forKey: usernameKey)
        SecItemDelete(baseQuery(account: passwordAccount) as CFDictionary)
    }

    #if DEBUG
    /// Debug-only hook for end-to-end device testing without typing on the Watch.
    public static func applyDebugLaunchArgumentsIfPresent() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-clearWebDAVConfig") {
            clear()
            print("WristNoteSync: cleared debug WebDAV configuration")
            return
        }
        guard let url = value(after: "-webdavURL", in: arguments),
              let username = value(after: "-webdavUsername", in: arguments),
              let password = value(after: "-webdavPassword", in: arguments)
        else { return }
        do {
            try save(urlString: url, username: username, password: password)
            print("WristNoteSync: applied debug WebDAV configuration")
        } catch {
            print("WristNoteSync: debug WebDAV configuration failed: \(error.localizedDescription)")
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
    #endif

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func isLocalNetworkHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower.hasSuffix(".local") { return true }
        let octets = lower.split(separator: ".", omittingEmptySubsequences: false).compactMap {
            Int($0)
        }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        return octets[0] == 10
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
            || octets[0] == 127
    }

    private static func keychainValue(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func setKeychainValue(_ value: String, account: String) throws {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw WebDAVSettingsError.keychain(status)
        }
    }
}
