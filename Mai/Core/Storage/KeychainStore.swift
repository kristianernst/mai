import Foundation
import Security

/// Account credentials use the Keychain on device and an isolated store in tests.
protocol SecretStore: Sendable {
    func save(_ value: String, for key: String)
    func load(for key: String) -> String
    func delete(for key: String)
}

struct KeychainStore: SecretStore {
    private func item(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.mai.agent.secrets", kSecAttrAccount: key]
    }

    func save(_ value: String, for key: String) {
        delete(for: key)
        guard !value.isEmpty else { return }
        let content = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock] as [CFString: Any]
        SecItemAdd(item(key).merging(content) { $1 } as CFDictionary, nil)
    }

    func load(for key: String) -> String {
        var result: AnyObject?
        SecItemCopyMatching(item(key).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func delete(for key: String) { SecItemDelete(item(key) as CFDictionary) }
}
