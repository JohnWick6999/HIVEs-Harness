import Foundation

/// 本地网关 Bearer Token 的安全存取:运行值存 Keychain,不落 config.json。
/// 旧版本的 `config.gateway.token` 仅作为迁移来源;保存配置/启动网关时会迁入 Keychain 并清空。
public enum GatewayTokenStore {
    public static let keychainKey = "gateway.bearer_token"

    public static func normalized(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 优先读 Keychain;若 Keychain 为空且存在旧 config token,顺带迁移到 Keychain 并返回。
    public static func load(keychain: any KeychainStoring, legacyConfigToken: String = "") -> String {
        let stored = ((try? keychain.string(forKey: keychainKey)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !stored.isEmpty { return stored }
        let legacy = normalized(legacyConfigToken)
        if !legacy.isEmpty {
            try? keychain.setString(legacy, forKey: keychainKey)
            return legacy
        }
        return ""
    }

    public static func save(_ token: String, keychain: any KeychainStoring) throws {
        let value = normalized(token)
        if value.isEmpty {
            try keychain.delete(forKey: keychainKey)
        } else {
            try keychain.setString(value, forKey: keychainKey)
        }
    }

    /// 把旧 config token 迁入 Keychain;已有 Keychain token 时保留 Keychain(优先)并返回 true 表示可清空旧字段。
    @discardableResult
    public static func migrateLegacy(configToken: String, keychain: any KeychainStoring) -> Bool {
        let legacy = normalized(configToken)
        guard !legacy.isEmpty else { return false }
        do {
            let existing = ((try? keychain.string(forKey: keychainKey)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if existing.isEmpty {
                try keychain.setString(legacy, forKey: keychainKey)
            }
            return true
        } catch {
            return false
        }
    }
}
