import Foundation

/// N8: 受控浏览器配置 `.hive/browser.json`。
/// 全局开关 `AppConfig.Agent.browserEnabled` 也必须开启。
public struct BrowserConfiguration: Codable, Sendable, Equatable {
    public static let relativePath = ".hive/browser.json"
    public static let disabled = BrowserConfiguration()

    public var version: Int
    public var enabled: Bool
    /// 允许导航/请求的公网域名;支持精确域与 `*.example.com` 子域通配;不支持 "*"。
    public var allowedDomains: [String]
    public var timeoutSeconds: Int
    public var maxTextChars: Int

    public init(
        version: Int = 1,
        enabled: Bool = false,
        allowedDomains: [String] = [],
        timeoutSeconds: Int = 30,
        maxTextChars: Int = 6_000
    ) {
        self.version = version
        self.enabled = enabled
        self.allowedDomains = allowedDomains
        self.timeoutSeconds = timeoutSeconds
        self.maxTextChars = maxTextChars
    }

    private enum CodingKeys: String, CodingKey {
        case version, enabled
        case allowedDomains = "allowed_domains"
        case timeoutSeconds = "timeout_seconds"
        case maxTextChars = "max_text_chars"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        allowedDomains = try c.decodeIfPresent([String].self, forKey: .allowedDomains) ?? []
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 30
        maxTextChars = try c.decodeIfPresent(Int.self, forKey: .maxTextChars) ?? 6_000
    }
}

public enum BrowserPolicyError: Error, LocalizedError, Equatable {
    case invalidConfiguration(String)
    case notAllowed(String)
    case unsafeURL(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let reason): return "浏览器配置无效: \(reason)"
        case .notAllowed(let reason): return "浏览器域名不允许: \(reason)"
        case .unsafeURL(let reason): return "浏览器 URL 不安全: \(reason)"
        }
    }
}

public enum BrowserRequestDecision: Sendable, Equatable {
    case allow
    case block(String)

    public var isAllowed: Bool {
        if case .allow = self { return true }
        return false
    }
}

public struct BrowserConfigurationStore: Sendable {
    public let workspace: URL
    public init(workspace: URL) { self.workspace = workspace }

    public func load() throws -> BrowserConfiguration {
        let file = workspace.appendingPathComponent(BrowserConfiguration.relativePath)
        guard FileManager.default.fileExists(atPath: file.path) else { return .disabled }
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            throw BrowserPolicyError.invalidConfiguration("无法读取 .hive/browser.json: \(error.localizedDescription)")
        }
        let config: BrowserConfiguration
        do { config = try JSONDecoder().decode(BrowserConfiguration.self, from: data) } catch {
            throw BrowserPolicyError.invalidConfiguration("JSON 解析失败: \(error.localizedDescription)")
        }
        try Self.validate(config)
        return config
    }

    public static func validate(_ config: BrowserConfiguration) throws {
        guard config.version == 1 else {
            throw BrowserPolicyError.invalidConfiguration("仅支持 version=1")
        }
        guard (1...120).contains(config.timeoutSeconds) else {
            throw BrowserPolicyError.invalidConfiguration("timeout_seconds 必须在 1...120")
        }
        guard (500...20_000).contains(config.maxTextChars) else {
            throw BrowserPolicyError.invalidConfiguration("max_text_chars 必须在 500...20000")
        }
        guard config.allowedDomains.count <= 50 else {
            throw BrowserPolicyError.invalidConfiguration("allowed_domains 最多 50 条")
        }
        if config.enabled, config.allowedDomains.isEmpty {
            throw BrowserPolicyError.invalidConfiguration("启用时 allowed_domains 不能为空")
        }
        var seen = Set<String>()
        for raw in config.allowedDomains {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var domain = value
            if domain.hasPrefix("*.") { domain.removeFirst(2) }
            guard !domain.isEmpty, domain.count <= 253,
                  !domain.contains("*"), !domain.contains("/"), !domain.contains(":"),
                  !domain.contains("@"), !domain.contains(" "), !domain.hasPrefix("."),
                  !domain.hasSuffix("."),
                  domain.split(separator: ".").allSatisfy({ !$0.isEmpty })
            else {
                throw BrowserPolicyError.invalidConfiguration("非法域名: \(raw)")
            }
            let isIP = domain.split(separator: ".").count == 4
                && domain.split(separator: ".").allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
            guard !isIP else {
                throw BrowserPolicyError.invalidConfiguration("allowlist 不支持 IP 字面量: \(raw)")
            }
            guard seen.insert(value).inserted else {
                throw BrowserPolicyError.invalidConfiguration("allowed_domains 重复: \(raw)")
            }
        }
    }
}

/// 域名 allowlist + URL 安全判定;用于工具预检与 CDP Fetch 拦截。
public struct BrowserPolicy: Sendable {
    public let configuration: BrowserConfiguration
    public let dnsResolver: URLSafety.Resolver

    public init(
        configuration: BrowserConfiguration,
        dnsResolver: @escaping URLSafety.Resolver = URLSafety.systemResolver
    ) {
        self.configuration = configuration
        self.dnsResolver = dnsResolver
    }

    public func isAllowedHost(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        for raw in configuration.allowedDomains {
            let entry = raw.lowercased()
            if entry.hasPrefix("*.") {
                let suffix = String(entry.dropFirst(2))
                if normalized.hasSuffix("." + suffix), normalized != suffix { return true }
            } else if normalized == entry {
                return true
            }
        }
        return false
    }

    /// 同步导航目标检查(协议/凭据/allowlist),不做 DNS。
    public func isAllowedNavigation(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), !host.isEmpty
        else { return false }
        return isAllowedHost(host)
    }

    /// 导航前完整检查:allowlist + 解析地址必须是公网。
    public func validateNavigation(_ url: URL) async throws {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw BrowserPolicyError.unsafeURL("只允许 http/https")
        }
        guard url.user == nil, url.password == nil else {
            throw BrowserPolicyError.unsafeURL("URL 不允许包含凭据")
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            throw BrowserPolicyError.unsafeURL("缺少主机名")
        }
        guard isAllowedHost(host) else {
            throw BrowserPolicyError.notAllowed("\(host) 不在 .hive/browser.json allowed_domains 中")
        }
        do {
            let addresses = try await URLSafety.validateAndResolve(url, dnsResolver: dnsResolver)
            if addresses.isEmpty { throw BrowserPolicyError.unsafeURL("无法解析主机 \(host)") }
        } catch let error as BrowserPolicyError {
            throw error
        } catch {
            throw BrowserPolicyError.unsafeURL(error.localizedDescription)
        }
    }

    /// CDP Fetch 拦截用:每个网络请求(含重定向/子资源)都重新判定。
    /// 允许:allowlist 内且解析为公网 IP 的 http/https;以及 about/data/blob 内部资源。
    public func decision(for urlString: String) async -> BrowserRequestDecision {
        guard let url = URL(string: urlString) else {
            return .block("无效 URL")
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "data" || scheme == "blob" {
            return .allow
        }
        guard scheme == "http" || scheme == "https" else {
            return .block("协议不允许: \(scheme)")
        }
        guard url.user == nil, url.password == nil else {
            return .block("URL 含凭据")
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .block("缺少主机名")
        }
        guard isAllowedHost(host) else {
            return .block("域名不在 allowlist: \(host)")
        }
        do {
            _ = try await URLSafety.validateAndResolve(url, dnsResolver: dnsResolver)
            return .allow
        } catch {
            return .block("地址不安全: \(error.localizedDescription)")
        }
    }
}

public struct BrowserPage: Sendable, Equatable {
    public let finalURL: URL
    public let title: String
    public let text: String
    public let screenshotPath: String?
    public let blockedRequests: [String]

    public init(
        finalURL: URL,
        title: String,
        text: String,
        screenshotPath: String? = nil,
        blockedRequests: [String] = []
    ) {
        self.finalURL = finalURL
        self.title = title
        self.text = text
        self.screenshotPath = screenshotPath
        self.blockedRequests = blockedRequests
    }
}

/// 浏览器交互步骤(N8b)。步骤只允许受控动作,不允许任意 JS。
public struct BrowserStep: Codable, Sendable, Equatable {
    public var type: String
    public var selector: String?
    public var text: String?
    public var clear: Bool?
    public var key: String?
    public var direction: String?
    public var amount: Int?
    public var ms: Int?

    public init(
        type: String, selector: String? = nil, text: String? = nil, clear: Bool? = nil,
        key: String? = nil, direction: String? = nil, amount: Int? = nil, ms: Int? = nil
    ) {
        self.type = type
        self.selector = selector
        self.text = text
        self.clear = clear
        self.key = key
        self.direction = direction
        self.amount = amount
        self.ms = ms
    }
}

public enum BrowserStepError: Error, LocalizedError, Equatable {
    case invalid(String)
    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "browser_interact 步骤无效: \(reason)"
        }
    }
}

public enum BrowserStepValidator {
    public static let maxSteps = 12
    public static let allowedKeys: Set<String> = ["Enter", "Tab", "Escape", "Backspace", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"]

    /// 校验并返回不含输入文本的步骤摘要(用于结果/审批展示,避免把密码写入台账)。
    public static func validate(_ steps: [BrowserStep]) throws -> [String] {
        guard !steps.isEmpty else { throw BrowserStepError.invalid("至少需要一个步骤") }
        guard steps.count <= maxSteps else { throw BrowserStepError.invalid("最多 \(maxSteps) 步") }
        var summaries: [String] = []
        for (index, step) in steps.enumerated() {
            let number = index + 1
            switch step.type.lowercased() {
            case "click":
                let selector = (step.selector ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !selector.isEmpty, selector.count <= 300 else {
                    throw BrowserStepError.invalid("第 \(number) 步 click 需要 selector(≤300 字符)")
                }
                summaries.append("click \(selector)")
            case "type":
                let selector = (step.selector ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !selector.isEmpty, selector.count <= 300 else {
                    throw BrowserStepError.invalid("第 \(number) 步 type 需要 selector(≤300 字符)")
                }
                let text = step.text ?? ""
                guard text.count <= 4_000 else { throw BrowserStepError.invalid("第 \(number) 步 type 文本过长(≤4000)") }
                summaries.append("type \(selector) (\(text.count) chars)")
            case "press":
                let key = step.key ?? ""
                guard allowedKeys.contains(key) else {
                    throw BrowserStepError.invalid("第 \(number) 步 press 仅支持: \(allowedKeys.sorted().joined(separator: ", "))")
                }
                summaries.append("press \(key)")
            case "wait":
                let ms = step.ms ?? 500
                guard (0...5_000).contains(ms) else { throw BrowserStepError.invalid("第 \(number) 步 wait ms 必须在 0...5000") }
                summaries.append("wait \(ms)ms")
            case "scroll":
                let direction = (step.direction ?? "down").lowercased()
                guard direction == "down" || direction == "up" else {
                    throw BrowserStepError.invalid("第 \(number) 步 scroll direction 仅支持 up/down")
                }
                let amount = step.amount ?? 600
                guard (0...4_000).contains(amount) else { throw BrowserStepError.invalid("第 \(number) 步 scroll amount 必须在 0...4000") }
                summaries.append("scroll \(direction) \(amount)")
            default:
                throw BrowserStepError.invalid("第 \(number) 步不支持的动作: \(step.type)(可用 click/type/press/wait/scroll)")
            }
        }
        return summaries
    }
}

public enum BrowserError: Error, LocalizedError, Equatable {
    case notEnabled
    case chromeUnavailable(String)
    case launchFailed(String)
    case devToolsTimeout
    case websocketFailed(String)
    case navigationFailed(String)
    case cdpError(String)
    case actionFailed(String)
    case timeout
    case noPage

    public var errorDescription: String? {
        switch self {
        case .notEnabled: return "受控浏览器未启用:需要全局 browserEnabled 与 .hive/browser.json enabled=true"
        case .chromeUnavailable(let path): return "找不到可用 Chrome: \(path)"
        case .launchFailed(let reason): return "Chrome 启动失败: \(reason)"
        case .devToolsTimeout: return "Chrome DevTools 端口等待超时"
        case .websocketFailed(let reason): return "Chrome DevTools WebSocket 失败: \(reason)"
        case .navigationFailed(let reason): return "浏览器导航失败: \(reason)"
        case .cdpError(let reason): return "浏览器协议错误: \(reason)"
        case .actionFailed(let reason): return "浏览器交互失败: \(reason)"
        case .timeout: return "浏览器操作超时"
        case .noPage: return "未找到 Chrome 页面目标"
        }
    }
}

/// 浏览器驱动抽象:真实实现为 ChromeCDPDriver;测试可注入 mock。
public protocol BrowserDriver: Sendable {
    func open(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL
    ) async throws -> BrowserPage

    /// 同一页面内执行多步受控交互(click/type/press/wait/scroll),返回操作后的页面摘要。
    func interact(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL,
        steps: [BrowserStep]
    ) async throws -> BrowserPage
}

public extension BrowserDriver {
    func interact(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL,
        steps: [BrowserStep]
    ) async throws -> BrowserPage {
        // 测试 mock 默认沿用 open;真实 ChromeCDPDriver 覆盖。
        try await open(url: url, policy: policy, configuration: configuration, artifactsDirectory: artifactsDirectory)
    }
}
