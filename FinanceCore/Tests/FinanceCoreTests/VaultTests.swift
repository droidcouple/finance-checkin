#if canImport(CryptoKit)
import XCTest
import CryptoKit
@testable import FinanceCore

final class VaultTests: XCTestCase {
    func testRoundTripAndTamper() throws {
        let key = Vault.newKey()
        let portfolio = DemoData.portfolio(today: IndianCalendar.date(2026, 12, 21))
        let sealed = try Vault.seal(portfolio, key: key)
        XCTAssertEqual(sealed.prefix(4), Vault.magic)
        // Nothing readable in the file.
        XCTAssertNil(String(data: sealed, encoding: .utf8).flatMap { $0.contains("Reliance") ? $0 : nil })

        let opened = try Vault.open(sealed, key: key)
        XCTAssertEqual(opened.checkIns.map(\.id), portfolio.checkIns.map(\.id))

        XCTAssertThrowsError(try Vault.open(sealed, key: Vault.newKey()))
        var tampered = sealed
        tampered[tampered.count - 5] ^= 0xFF
        XCTAssertThrowsError(try Vault.open(tampered, key: key))
        var badHeader = sealed
        badHeader[4] = 9
        XCTAssertThrowsError(try Vault.open(badHeader, key: key))
    }

    func testStoreWritesPrivateFile() throws {
        struct FixedKey: VaultKeyProvider { let k: SymmetricKey; func key() throws -> SymmetricKey { k } }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = VaultStore(url: dir.appendingPathComponent("v.fcvault"), keyProvider: FixedKey(k: Vault.newKey()))
        var p = Portfolio()
        p.addProfile(name: "Test", pan: "ABCPT1234Z")
        try store.save(p)
        let perms = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
        XCTAssertEqual(try store.load().profiles.first?.pan, "ABCPT1234Z")
        try store.destroy()
        XCTAssertFalse(store.exists)
    }
}
#endif
