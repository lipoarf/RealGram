import Foundation
import Security

/// Keeps the user's .p12 in the keychain of this phone: in no backup, on no other device.
public enum RealGramCertificateStore {
    private struct Item: Codable {
        var p12: Data
        var password: String
    }

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "realgram.update-certificate",
        kSecAttrAccount as String: "p12"
    ]

    /// The keychain's own answer, `errSecSuccess` when the certificate is kept.
    public static func save(p12: Data, password: String) -> OSStatus {
        guard let data = try? JSONEncoder().encode(Item(p12: p12, password: password)) else {
            return errSecParam
        }
        self.remove()
        var item = self.query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil)
    }

    public static func load() -> RealGramSigningIdentity? {
        var query = self.query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data, let item = try? JSONDecoder().decode(Item.self, from: data) else {
            return nil
        }
        return try? RealGramSigningIdentity(p12: item.p12, password: item.password)
    }

    public static func remove() {
        SecItemDelete(self.query as CFDictionary)
    }
}
