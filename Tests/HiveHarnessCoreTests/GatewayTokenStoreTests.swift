import Foundation
@testable import HiveHarnessCore
import Testing

private final class MemoryGatewayKeychain: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    var failWrites = false

    func string(forKey key: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    func setString(_ value: String, forKey key: String) throws {
        lock.lock(); defer { lock.unlock() }
        if failWrites { throw KeychainError.unexpectedStatus(-1) }
        values[key] = value
    }

    func delete(forKey key: String) throws {
        lock.lock(); defer { lock.unlock() }
        values.removeValue(forKey: key)
    }

    func raw(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }
}

@Suite("网关 Token Keychain 存储（N5）")
struct GatewayTokenStoreTests {
    @Test("Keychain 优先/清理; 旧 config token 可迁移")
    func keychainRoundtripAndMigration() {
        let keychain = MemoryGatewayKeychain()
        let legacy = "legacy-token-123"
        #expect(GatewayTokenStore.load(keychain: keychain, legacyConfigToken: legacy) == legacy)
        #expect(keychain.raw(GatewayTokenStore.keychainKey) == legacy)
        #expect(GatewayTokenStore.migrateLegacy(configToken: legacy, keychain: keychain))

        try? GatewayTokenStore.save("  new-token  ", keychain: keychain)
        #expect(keychain.raw(GatewayTokenStore.keychainKey) == "new-token")
        #expect(GatewayTokenStore.load(keychain: keychain, legacyConfigToken: "old") == "new-token")

        try? GatewayTokenStore.save("   ", keychain: keychain)
        #expect(keychain.raw(GatewayTokenStore.keychainKey) == nil)
        #expect(GatewayTokenStore.load(keychain: keychain) == "")
    }

    @Test("Keychain 写入失败时不谎报迁移成功")
    func migrationFailure() throws {
        let keychain = MemoryGatewayKeychain()
        keychain.failWrites = true
        #expect(!GatewayTokenStore.migrateLegacy(configToken: "legacy", keychain: keychain))
        #expect(keychain.raw(GatewayTokenStore.keychainKey) == nil)
        #expect(throws: KeychainError.self) {
            try GatewayTokenStore.save("token", keychain: keychain)
        }
    }
}
