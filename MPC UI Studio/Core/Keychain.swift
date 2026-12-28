//
//  Keychain.swift
//  MPC UI Studio
//
//  Minimal generic-password storage for the Anthropic API key.
//

import Foundation
import Security

nonisolated enum Keychain {
    static let service = "Plugin Studio"
    /// The service name used before the app was renamed; read once and moved across.
    private static let legacyService = "MPC UI Studio"

    static func read(_ account: String) -> String? {
        if let value = read(account, service: service) { return value }
        guard let old = read(account, service: legacyService) else { return nil }
        if write(old, account: account) { SecItemDelete(base(account, service: legacyService) as CFDictionary) }
        return old
    }

    private static func read(_ account: String, service: String) -> String? {
        var query = base(account, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Stores `value`, replacing any existing item. An empty value removes it.
    @discardableResult
    static func write(_ value: String, account: String) -> Bool {
        delete(account)
        guard !value.isEmpty else { return true }
        var query = base(account)
        query[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }

    private static func base(_ account: String, service: String = service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
