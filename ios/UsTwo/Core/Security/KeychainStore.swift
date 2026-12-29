import Foundation
import Security

public protocol SecureStoreProtocol: Sendable {
    func setString(_ value: String, forKey key: String) throws
    func getString(forKey key: String) -> String?
    func delete(forKey key: String)
    func wipeAll()
}

/// Device-bound Keychain store (never syncs sensitive auth tokens to iCloud Keychain or App Group).
public final class KeychainStore: SecureStoreProtocol, @unchecked Sendable {
    private let service: String

    public init(service: String = Bundle.main.bundleIdentifier ?? "com.ustwo.app") {
        self.service = service
    }

    public enum Key {
        public static let accessToken = "ustwo.auth.access_token"
        public static let refreshToken = "ustwo.auth.refresh_token"
        public static let userId = "ustwo.auth.user_id"
        public static let deviceIdentifier = "ustwo.device.identifier"
        public static let deviceSessionId = "ustwo.device.session_id"
        public static let appLockEnabled = "ustwo.security.app_lock_enabled"
        public static let customSupabaseURL = "ustwo.server.supabase_url"
        public static let customSupabasePublishableKey = "ustwo.server.supabase_publishable_key"
        public static let authOrigin = "ustwo.auth.origin"
        public static let pendingInvitation = "ustwo.auth.pending_invitation"
    }

    public func setString(_ value: String, forKey key: String) throws {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(update)) }
        let item = query.merging([
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, kSecValueData as String: data
        ]) { _, value in value }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func getString(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    public func wipeAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Stable per-install device identifier (preserves identity across app restarts, regenerated on wipe).
    public func stableDeviceIdentifier() -> String {
        if let existing = getString(forKey: Key.deviceIdentifier), !existing.isEmpty {
            return existing
        }
        let generated = "ios-\(UUID().uuidString.lowercased())"
        try? setString(generated, forKey: Key.deviceIdentifier)
        return generated
    }
}

/// In-memory Keychain double for deterministic unit testing.
public final class InMemorySecureStore: SecureStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init() {}

    public func setString(_ value: String, forKey key: String) throws {
        lock.lock()
        storage[key] = value
        lock.unlock()
    }

    public func getString(forKey key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func delete(forKey key: String) {
        lock.lock()
        storage.removeValue(forKey: key)
        lock.unlock()
    }

    public func wipeAll() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }
}
