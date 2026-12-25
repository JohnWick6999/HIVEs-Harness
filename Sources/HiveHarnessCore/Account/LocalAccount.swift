import Foundation

/// 本机可选账号：不是云账号/无密码/无邮箱。仅保存显示名与「非敏感设置快照」，
/// 方便卸载重装后从本机工作区 `.hive/local-account/account.json` 快速恢复设置。
public struct LocalAccount: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var displayName: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String = "local-" + UUID().uuidString.prefix(8).lowercased(), displayName: String, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.displayName = displayName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct LocalAccountProfile: Codable, Sendable, Equatable {
    public var schema: String
    public var account: LocalAccount
    /// 非敏感设置快照：AppConfig 的 models/providers/agent/...；**不应包含 API Key / Gateway Token**。
    public var config: AppConfig
    /// UI/外观偏好：appearanceTheme / glassIntensity / sidebarWidth / showTokenUsageBar / sidebarExpanded / selectedPersona。
    public var uiPreferences: [String: AnyCodable]
    public var savedAt: Date
    public var secretsExcluded: Bool

    public init(schema: String = LocalAccountStore.schema, account: LocalAccount, config: AppConfig, uiPreferences: [String: AnyCodable], savedAt: Date = Date(), secretsExcluded: Bool = true) {
        self.schema = schema
        self.account = account
        self.config = config
        self.uiPreferences = uiPreferences
        self.savedAt = savedAt
        self.secretsExcluded = secretsExcluded
    }
}

public enum LocalAccountError: Error, LocalizedError, Equatable {
    case emptyDisplayName
    case noAccount
    case corruptProfile(String)
    public var errorDescription: String? {
        switch self {
        case .emptyDisplayName: return "请填写显示名(例如 Beta Tester)"
        case .noAccount: return "尚未创建本地账号"
        case .corruptProfile(let reason): return "本地账号文件无法读取: \(reason)"
        }
    }
}

/// 文件位置: `<workspace>/.hive/local-account/account.json`（默认工作区 `~/Documents/HiveHarness`，卸载 App 后通常保留）。
/// 只写本机；不联网；不写 Keychain API Key/Gateway token。
public final class LocalAccountStore: @unchecked Sendable {
    public static let schema = "hive.local-account.v1"
    public let workspace: URL

    public init(workspace: URL) {
        self.workspace = workspace.standardizedFileURL.resolvingSymlinksInPath()
    }

    public var directoryURL: URL {
        workspace.appendingPathComponent(".hive/local-account", isDirectory: true)
    }

    public var profileURL: URL {
        directoryURL.appendingPathComponent("account.json")
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: profileURL.path)
    }

    public static func sanitized(_ config: AppConfig) -> AppConfig {
        var safe = config
        // 网关 Token 永不入 profile；API Key 本就不在 AppConfig 中(Keychain only)。
        safe.gateway.token = ""
        return safe
    }

    public func loadProfile() -> LocalAccountProfile? {
        guard let data = try? Data(contentsOf: profileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let profile = try? decoder.decode(LocalAccountProfile.self, from: data),
              profile.schema == Self.schema,
              !profile.account.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return profile
    }

    @discardableResult
    public func register(displayName raw: String, config: AppConfig, uiPreferences: [String: AnyCodable]) throws -> LocalAccountProfile {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LocalAccountError.emptyDisplayName }
        let now = Date()
        let account = LocalAccount(displayName: String(name.prefix(40)), createdAt: now, updatedAt: now)
        let profile = LocalAccountProfile(account: account, config: Self.sanitized(config), uiPreferences: uiPreferences, savedAt: now)
        try write(profile)
        return profile
    }

    @discardableResult
    public func save(config: AppConfig, uiPreferences: [String: AnyCodable]) throws -> LocalAccountProfile? {
        guard var profile = loadProfile() else { return nil }
        profile.account.updatedAt = Date()
        profile.config = Self.sanitized(config)
        profile.uiPreferences = uiPreferences
        profile.savedAt = Date()
        profile.secretsExcluded = true
        try write(profile)
        return profile
    }

    @discardableResult
    public func rename(_ raw: String) throws -> LocalAccountProfile? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LocalAccountError.emptyDisplayName }
        guard var profile = loadProfile() else { return nil }
        profile.account.displayName = String(name.prefix(40))
        profile.account.updatedAt = Date()
        profile.savedAt = Date()
        try write(profile)
        return profile
    }

    public func delete() throws {
        if FileManager.default.fileExists(atPath: profileURL.path) {
            try FileManager.default.removeItem(at: profileURL)
        }
    }

    private func write(_ profile: LocalAccountProfile) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)
        try data.write(to: profileURL, options: .atomic)
    }
}
