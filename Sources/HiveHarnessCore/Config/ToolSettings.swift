import Foundation

/// 工具开关与可选在线增强设置。默认：新增本地实用工具开启、在线非本地工具关闭。
/// API Key 不在此结构内（Keychain: `tools.online.api_key`）。
public struct ToolSettings: Codable, Sendable, Equatable {
    /// 扩展实用工具（calc/json_query/datetime/hash_text/diff_text/regex）总开关；不影响核心读写/记忆/计划工具。
    public var utilityToolsEnabled: Bool
    /// 单项关闭的扩展工具名（仅对 utilityToolNames 生效）。
    public var disabledTools: [String]
    /// 在线增强（非本地）总开关；默认关闭。启用后仍需完全控制模式 + 审批（与 web_search 同一外部执行边界）。
    public var onlineEnabled: Bool
    /// 在线 provider：`jina`（网页正文提取，可免 Key）或 `tavily`（搜索 + 提取，需 Key）。
    public var onlineProvider: String
    /// 保留字段：自定义端点（当前实现使用 provider 固定官方端点；留空）。
    public var onlineEndpoint: String

    /// 按 provider 分槽的 Keychain key（避免 Tavily Key 在切换 provider 时被发给 Jina）。
    public static func onlineKeychainKey(provider: String) -> String {
        let p = provider.lowercased() == "tavily" ? "tavily" : "jina"
        return "tools.\(p).api_key"
    }
    /// 旧/兼容常量；新代码请用 onlineKeychainKey(provider:)。
    public static let onlineAPIKeyKey = "tools.online.api_key"
    public static let utilityToolNames = ["calc", "json_query", "datetime", "hash_text", "diff_text", "regex"]
    public static let onlineToolNames = ["web_extract", "online_search"]
    public static let defaultProvider = "jina"

    public init(
        utilityToolsEnabled: Bool = true,
        disabledTools: [String] = [],
        onlineEnabled: Bool = false,
        onlineProvider: String = "jina",
        onlineEndpoint: String = ""
    ) {
        self.utilityToolsEnabled = utilityToolsEnabled
        self.disabledTools = disabledTools
        self.onlineEnabled = onlineEnabled
        self.onlineProvider = onlineProvider
        self.onlineEndpoint = onlineEndpoint
    }

    private enum CodingKeys: String, CodingKey {
        case utilityToolsEnabled = "utility_tools_enabled"
        case disabledTools = "disabled_tools"
        case onlineEnabled = "online_enabled"
        case onlineProvider = "online_provider"
        case onlineEndpoint = "online_endpoint"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        utilityToolsEnabled = try c.decodeIfPresent(Bool.self, forKey: .utilityToolsEnabled) ?? true
        disabledTools = try c.decodeIfPresent([String].self, forKey: .disabledTools) ?? []
        onlineEnabled = try c.decodeIfPresent(Bool.self, forKey: .onlineEnabled) ?? false
        onlineProvider = try c.decodeIfPresent(String.self, forKey: .onlineProvider) ?? Self.defaultProvider
        onlineEndpoint = try c.decodeIfPresent(String.self, forKey: .onlineEndpoint) ?? ""
    }

    public func isUtilityEnabled(_ name: String) -> Bool {
        guard utilityToolsEnabled, Self.utilityToolNames.contains(name) else { return false }
        return !disabledTools.contains(name)
    }

    public var normalizedProvider: String {
        let p = onlineProvider.lowercased()
        return (p == "tavily") ? "tavily" : "jina"
    }
}
