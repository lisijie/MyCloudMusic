import Foundation
#if canImport(Security)
import Security
#endif

public protocol CredentialStore: Sendable {
    func savePassword(_ password: String, account: String, host: String) throws
    func loadPassword(account: String, host: String) throws -> String?
    func deletePassword(account: String, host: String)
}

public enum CredentialStoreError: LocalizedError {
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .keychain(let status):
            return String(localized: "Unable to access the keychain (error \(status))", bundle: .module, locale: AppLocalization.locale(for: .module))
        }
    }
}

/// Passwords are stored in the keychain, never in UserDefaults.
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String

    public init(service: String = "com.yunxi.music.credentials") {
        self.service = service
    }

    private func accountKey(account: String, host: String) -> String {
        "\(account)@\(host)"
    }

    public func savePassword(_ password: String, account: String, host: String) throws {
        #if canImport(Security)
        let key = accountKey(account: account, host: host)
        let data = Data(password.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CredentialStoreError.keychain(status)
        }
        #else
        _ = password
        #endif
    }

    public func loadPassword(account: String, host: String) throws -> String? {
        #if canImport(Security)
        let key = accountKey(account: account, host: host)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw CredentialStoreError.keychain(status)
        }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    public func deletePassword(account: String, host: String) {
        #if canImport(Security)
        let key = accountKey(account: account, host: host)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}
