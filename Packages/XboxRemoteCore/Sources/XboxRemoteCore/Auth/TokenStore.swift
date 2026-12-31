import Foundation
#if canImport(Security)
import Security
#endif

public protocol TokenStoreProtocol: Sendable {
    func saveOAuthTokens(_ tokens: StoredOAuthTokens) throws
    func loadOAuthTokens() throws -> StoredOAuthTokens?
    func clearAll() throws
}

public enum KeychainStoreError: LocalizedError, Equatable, Sendable {
    case unhandledStatus(Int32)
    case encodingFailed
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .unhandledStatus(let status):
            return "Keychain operation failed with OSStatus \(status)."
        case .encodingFailed:
            return "Failed to encode authentication tokens for Keychain storage."
        case .decodingFailed:
            return "Saved Keychain token data was unreadable."
        }
    }
}

#if canImport(Security)
public final class KeychainTokenStore: TokenStoreProtocol, @unchecked Sendable {
    private let service: String
    private let account: String
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        service: String = "com.xboxremotetv.auth",
        account: String = "microsoft.oauth.tokens"
    ) {
        self.service = service
        self.account = account
    }

    public func saveOAuthTokens(_ tokens: StoredOAuthTokens) throws {
        lock.lock()
        defer { lock.unlock() }

        guard let payload = try? encoder.encode(tokens) else {
            throw KeychainStoreError.encodingFailed
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: payload,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var insertQuery = baseQuery
            insertQuery[kSecValueData as String] = payload
            insertQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(insertQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainStoreError.unhandledStatus(addStatus)
            }
            return
        }

        throw KeychainStoreError.unhandledStatus(updateStatus)
    }

    public func loadOAuthTokens() throws -> StoredOAuthTokens? {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainStoreError.unhandledStatus(status)
        }
        guard let data = item as? Data else {
            throw KeychainStoreError.decodingFailed
        }
        guard let tokens = try? decoder.decode(StoredOAuthTokens.self, from: data) else {
            throw KeychainStoreError.decodingFailed
        }
        return tokens
    }

    public func clearAll() throws {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unhandledStatus(status)
        }
    }
}
#endif

public final class InMemoryTokenStore: TokenStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: StoredOAuthTokens?

    public init(initial: StoredOAuthTokens? = nil) {
        self.tokens = initial
    }

    public func saveOAuthTokens(_ tokens: StoredOAuthTokens) throws {
        lock.lock()
        defer { lock.unlock() }
        self.tokens = tokens
    }

    public func loadOAuthTokens() throws -> StoredOAuthTokens? {
        lock.lock()
        defer { lock.unlock() }
        return tokens
    }

    public func clearAll() throws {
        lock.lock()
        defer { lock.unlock() }
        tokens = nil
    }
}
