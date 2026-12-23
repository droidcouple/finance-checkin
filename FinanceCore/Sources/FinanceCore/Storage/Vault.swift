import Foundation
#if canImport(CryptoKit)
import CryptoKit

/// The on-disk format: the whole `Portfolio` as JSON, sealed with AES-256-GCM.
///
///     "FCV1" | 1-byte format version | AES.GCM combined box (nonce ‖ ciphertext ‖ tag)
///
/// The header is authenticated as associated data, so a tampered header fails to open.
/// Keeping the format self-contained (one sealed blob, key held separately) is what
/// lets export and end-to-end-encrypted iCloud sync be added later: the blob can be
/// copied anywhere, and only the key needs a new home (e.g. wrapped with a passphrase).
public enum Vault {
    public static let magic = Data("FCV1".utf8)
    public static let formatVersion: UInt8 = 1

    public enum VaultError: Error, LocalizedError {
        case notAVault, unsupportedVersion(UInt8), decryptionFailed
        public var errorDescription: String? {
            switch self {
            case .notAVault: return "The data file isn't a Finance Checkin vault."
            case .unsupportedVersion(let v): return "The data file was written by a newer version (format \(v))."
            case .decryptionFailed: return "The data file couldn't be decrypted with this Mac's key."
            }
        }
    }

    static var header: Data { magic + Data([formatVersion]) }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    public static func seal(_ portfolio: Portfolio, key: SymmetricKey) throws -> Data {
        let json = try encoder().encode(portfolio)
        let box = try AES.GCM.seal(json, using: key, authenticating: header)
        guard let combined = box.combined else { throw VaultError.decryptionFailed }
        return header + combined
    }

    public static func open(_ data: Data, key: SymmetricKey) throws -> Portfolio {
        guard data.count > header.count, data.prefix(magic.count) == magic else { throw VaultError.notAVault }
        let version = data[data.startIndex + magic.count]
        guard version == formatVersion else { throw VaultError.unsupportedVersion(version) }
        do {
            let box = try AES.GCM.SealedBox(combined: data.dropFirst(header.count))
            let json = try AES.GCM.open(box, using: key, authenticating: header)
            return try decoder().decode(Portfolio.self, from: json)
        } catch let e as DecodingError {
            throw e
        } catch {
            throw VaultError.decryptionFailed
        }
    }

    public static func newKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    /// SHA-256 of a file's bytes, to recognise a statement imported before without keeping it.
    public static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Supplies the vault key. The app's implementation keeps it in the Keychain.
public protocol VaultKeyProvider {
    func key() throws -> SymmetricKey
}

/// Reads and writes the encrypted vault file.
public final class VaultStore {
    public let url: URL
    private let keyProvider: VaultKeyProvider

    public init(url: URL, keyProvider: VaultKeyProvider) {
        self.url = url
        self.keyProvider = keyProvider
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func load() throws -> Portfolio {
        guard exists else { return Portfolio() }
        let data = try Data(contentsOf: url)
        return try Vault.open(data, key: keyProvider.key())
    }

    public func save(_ portfolio: Portfolio) throws {
        let sealed = try Vault.seal(portfolio, key: keyProvider.key())
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try sealed.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        // Keep the vault out of Time Machine / iCloud backups of the container until
        // end-to-end-encrypted sync is designed deliberately.
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }

    /// Overwrites and removes the vault file.
    public func destroy() throws {
        guard exists else { return }
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil {
            try? Data(count: size).write(to: url)
        }
        try FileManager.default.removeItem(at: url)
    }
}
#endif
