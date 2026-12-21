import Foundation
import CryptoKit
import LocalAuthentication
import Security
import FinanceCore

/// Keeps the vault's AES-256 key in the Keychain.
///
/// The key item is:
/// - device-only (`WhenUnlockedThisDeviceOnly`): never synced, never in backups;
/// - protected by `.userPresence`: macOS releases it only after Touch ID or the Mac password;
/// - held in memory only while the app is unlocked.
///
/// If the app is built without a signing team (e.g. "Sign to Run Locally"), the data
/// protection keychain isn't available; the provider then falls back to the login keychain,
/// where the item is still only readable by this app without a prompt.
final class KeychainKeyProvider: VaultKeyProvider {
    enum KeyError: LocalizedError {
        case missingKey, keychain(OSStatus)
        var errorDescription: String? {
            switch self {
            case .missingKey:
                return "The encryption key for your data is missing from the Keychain, so the data file can't be opened."
            case .keychain(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
                return "Keychain: \(message)"
            }
        }
    }

    private static let service = "app.financecheckin.vault"
    private static let account = "vault-key-v1"

    private var cached: SymmetricKey?
    private var context: LAContext?
    private var allowCreatingKey = false

    func prepare(context: LAContext, allowCreatingKey: Bool) {
        self.context = context
        self.allowCreatingKey = allowCreatingKey
    }

    func key() throws -> SymmetricKey {
        if let cached { return cached }
        if let data = try read() {
            let key = SymmetricKey(data: data)
            cached = key
            return key
        }
        guard allowCreatingKey else { throw KeyError.missingKey }
        let key = Vault.newKey()
        try write(key.withUnsafeBytes { Data($0) })
        cached = key
        return key
    }

    func forget() {
        cached = nil
        context?.invalidate()
        context = nil
    }

    func deleteKey() throws {
        for useDataProtection in [true, false] {
            var q = baseQuery(dataProtection: useDataProtection)
            q.removeValue(forKey: kSecUseAuthenticationContext as String)
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement else { throw KeyError.keychain(status) }
        }
        forget()
    }

    // MARK: Keychain

    private func baseQuery(dataProtection: Bool) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
        if dataProtection { q[kSecUseDataProtectionKeychain as String] = true }
        if let context { q[kSecUseAuthenticationContext as String] = context }
        return q
    }

    private func read() throws -> Data? {
        for useDataProtection in [true, false] {
            var q = baseQuery(dataProtection: useDataProtection)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary, &out)
            switch status {
            case errSecSuccess: return out as? Data
            case errSecItemNotFound, errSecMissingEntitlement: continue
            default: throw KeyError.keychain(status)
            }
        }
        return nil
    }

    private func write(_ data: Data) throws {
        var error: Unmanaged<CFError>?
        if let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, &error) {
            var q = baseQuery(dataProtection: true)
            q[kSecValueData as String] = data
            q[kSecAttrAccessControl as String] = access
            q[kSecAttrLabel as String] = "Finance Checkin vault key"
            let status = SecItemAdd(q as CFDictionary, nil)
            if status == errSecSuccess { return }
            if status != errSecMissingEntitlement { throw KeyError.keychain(status) }
        }
        // Fallback for unsigned/locally-signed builds.
        var q = baseQuery(dataProtection: false)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q[kSecAttrLabel as String] = "Finance Checkin vault key"
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyError.keychain(status) }
    }
}
