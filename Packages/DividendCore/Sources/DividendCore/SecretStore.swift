import Foundation
import Security

public protocol SecretStore: Sendable {
    func read(_ key: String) throws -> String?
    func write(_ value: String, for key: String) throws
    func delete(_ key: String) throws
}

public struct KeychainError: Error { public let status: OSStatus }

public struct KeychainStore: SecretStore {
    private let service: String

    public init(service: String = "local.dividendsquirrel.kis") { self.service = service }

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    public func read(_ key: String) throws -> String? {
        var query = query(key)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ value: String, for key: String) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(key).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

public struct KISCredentials: Sendable {
    public let appKey, appSecret: String

    public init?(appKey: String, appSecret: String) {
        self.appKey = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appSecret = appSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        if self.appKey.isEmpty || self.appSecret.isEmpty { return nil }
    }
}

public struct CredentialVault: Sendable {
    static let tokenKey = "token"
    private let store: any SecretStore

    public init(store: any SecretStore) { self.store = store }

    public func load() throws -> KISCredentials? {
        guard let key = try store.read("appKey"), let secret = try store.read("appSecret") else { return nil }
        return KISCredentials(appKey: key, appSecret: secret)
    }

    public func save(_ credentials: KISCredentials) throws {
        try store.delete(Self.tokenKey)
        try store.write(credentials.appKey, for: "appKey")
        try store.write(credentials.appSecret, for: "appSecret")
    }

    public func clear() throws {
        for key in [Self.tokenKey, "appKey", "appSecret"] { try store.delete(key) }
    }
}
