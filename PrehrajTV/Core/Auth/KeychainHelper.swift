import Foundation
import Security

final class KeychainHelper: @unchecked Sendable {
    private let service: String

    init(service: String = APIConfig.keychainService) {
        self.service = service
    }

    // MARK: - Generic Data Operations

    @discardableResult
    func saveData(_ data: Data, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var newItem = query
        newItem[kSecValueData as String] = data
        newItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(newItem as CFDictionary, nil)
        return status == errSecSuccess
    }

    func loadData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    func clearAll() {
        delete(account: APIConfig.keychainCookiesAccount)
        delete(account: APIConfig.keychainCredentialsAccount)
        delete(account: APIConfig.keychainProfileAccount)
    }

    // MARK: - HTTPCookie Serialization

    private struct StoredCookie: Codable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let expires: Date?
        let isSecure: Bool
    }

    func saveCookies(_ cookies: [HTTPCookie]) {
        let mapped = cookies.map {
            StoredCookie(
                name: $0.name,
                value: $0.value,
                domain: $0.domain,
                path: $0.path,
                expires: $0.expiresDate,
                isSecure: $0.isSecure
            )
        }
        if let data = try? JSONEncoder().encode(mapped) {
            saveData(data, account: APIConfig.keychainCookiesAccount)
        }
    }

    func loadCookies() -> [HTTPCookie]? {
        guard let data = loadData(account: APIConfig.keychainCookiesAccount),
              let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) else {
            return nil
        }

        return stored.compactMap { item in
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: item.name,
                .value: item.value,
                .domain: item.domain,
                .path: item.path
            ]
            if let expires = item.expires {
                props[.expires] = expires
            }
            if item.isSecure {
                props[.secure] = "TRUE"
            }
            return HTTPCookie(properties: props)
        }
    }

    // MARK: - Account Profile Cache

    func saveProfile(_ profile: AccountProfile) {
        if let data = try? JSONEncoder().encode(profile) {
            saveData(data, account: APIConfig.keychainProfileAccount)
        }
    }

    func loadProfile() -> AccountProfile? {
        guard let data = loadData(account: APIConfig.keychainProfileAccount) else { return nil }
        return try? JSONDecoder().decode(AccountProfile.self, from: data)
    }
}
