import Foundation
import CryptoKit
import Security

/// AES-GCM encryption for sensitive derived data (OCR text, face embeddings).
struct SecureBox: Sendable {
    private let key: SymmetricKey
    init(key: SymmetricKey) { self.key = key }

    func seal(_ data: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key).combined else { throw LuminaError.keychain(-1) }
        return combined
    }
    func open(_ data: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
    }

    static func ephemeral() -> SecureBox { SecureBox(key: SymmetricKey(size: .bits256)) }

    static func fromKeychain(account: String = "analysis-key") throws -> SecureBox {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.lumina.photos",
            kSecAttrAccount as String: account,
        ]
        var read = query
        read[kSecReturnData as String] = true
        var out: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &out)
        if status == errSecSuccess, let data = out as? Data { return SecureBox(key: SymmetricKey(data: data)) }
        guard status == errSecItemNotFound else { throw LuminaError.keychain(status) }
        let key = SymmetricKey(size: .bits256)
        var add = query
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let s = SecItemAdd(add as CFDictionary, nil)
        guard s == errSecSuccess else { throw LuminaError.keychain(s) }
        return SecureBox(key: key)
    }
}
