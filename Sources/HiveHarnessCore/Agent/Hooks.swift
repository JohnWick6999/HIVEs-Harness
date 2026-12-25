import Foundation

/// N6: 本地生命周期 Hooks 事件。
public enum HookEvent: String, Codable, Sendable, CaseIterable {
    case runStart = "run.start"
    case runFinish = "run.finish"
    case runError = "run.error"
    case toolAfter = "tool.after"
    case fileWrite = "file.write"
    case gitCommit = "git.commit"
}

public struct HookDefinition: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// HookEvent.rawValue 之一(如 "file.write")
    public var event: String
    /// 匹配值:tool 名 / 工作区相对路径 glob / git 分支名;nil 或 "*" 表示所有
    public var matcher: String?
    /// 通过 N1 `run_command` 执行的单一简单命令(受 .hive/policy.json 约束)
    public var command: String
    public var timeoutSeconds: Int?
    public var description: String?
    public var enabled: Bool

    public init(
        id: String,
        event: String,
        matcher: String? = nil,
        command: String,
        timeoutSeconds: Int? = nil,
        description: String? = nil,
        enabled: Bool = true
    ) {
        self.id = id
        self.event = event
        self.matcher = matcher
        self.command = command
        self.timeoutSeconds = timeoutSeconds
        self.description = description
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, event, matcher, command, timeoutSeconds, description, enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        event = try container.decode(String.self, forKey: .event)
        matcher = try container.decodeIfPresent(String.self, forKey: .matcher)
        command = try container.decode(String.self, forKey: .command)
        timeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .timeoutSeconds)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

public struct HookConfiguration: Codable, Sendable, Equatable {
    public var version: Int
    /// 工作区级总开关;全局 `AppConfig.Agent.hooksEnabled` 也必须开启才会加载。
    public var enabled: Bool
    public var hooks: [HookDefinition]

    public static let relativePath = ".hive/hooks.json"
    public static let disabled = HookConfiguration(version: 1, enabled: false, hooks: [])

    public init(version: Int = 1, enabled: Bool = false, hooks: [HookDefinition] = []) {
        self.version = version
        self.enabled = enabled
        self.hooks = hooks
    }

    private enum CodingKeys: String, CodingKey {
        case version, enabled, hooks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        hooks = try container.decodeIfPresent([HookDefinition].self, forKey: .hooks) ?? []
    }
}

public enum HookConfigError: Error, LocalizedError, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Hooks 配置无效: \(reason)"
        }
    }
}

public struct HookTrigger: Sendable, Equatable {
    public let event: HookEvent
    public let subjects: [String]
    public let detail: String

    public init(event: HookEvent, subjects: [String] = [], detail: String = "") {
        self.event = event
        self.subjects = subjects
        self.detail = detail
    }
}

/// 读取/校验 `.hive/hooks.json` 并按事件/匹配值筛选要执行的 hooks。
/// Hooks 本身只能通过受控 `run_command` 执行:仍受 `.hive/policy.json` 白名单、
/// Seatbelt 沙箱、审批与运行台账约束;不执行任意 shell/TS 钩子代码。
public struct HookEngine: Sendable {
    public let workspace: URL

    public init(workspace: URL) {
        self.workspace = workspace
    }

    public func load() throws -> HookConfiguration {
        let file = workspace.appendingPathComponent(HookConfiguration.relativePath)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return .disabled
        }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            throw HookConfigError.invalid("无法读取 .hive/hooks.json: \(error.localizedDescription)")
        }
        let config: HookConfiguration
        do {
            config = try JSONDecoder().decode(HookConfiguration.self, from: data)
        } catch {
            throw HookConfigError.invalid("JSON 解析失败: \(error.localizedDescription)")
        }
        try Self.validate(config)
        return config
    }

    static func validate(_ config: HookConfiguration) throws {
        guard config.version == 1 else {
            throw HookConfigError.invalid("仅支持 version=1(收到 \(config.version))")
        }
        guard config.hooks.count <= 32 else {
            throw HookConfigError.invalid("hooks 最多 32 条")
        }
        var ids = Set<String>()
        for hook in config.hooks {
            let id = hook.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 64, id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
                throw HookConfigError.invalid("hook id 仅允许字母/数字/._- 且不超过 64 字符: \(hook.id)")
            }
            guard ids.insert(id).inserted else {
                throw HookConfigError.invalid("hook id 重复: \(id)")
            }
            guard HookEvent(rawValue: hook.event) != nil else {
                throw HookConfigError.invalid("未知事件 \(hook.event)(可用: run.start/run.finish/run.error/tool.after/file.write/git.commit)")
            }
            let command = hook.command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !command.isEmpty, command.count <= 2_000 else {
                throw HookConfigError.invalid("hook \(id) 的 command 为空或超过 2000 字符")
            }
            if let timeout = hook.timeoutSeconds, !(1...600).contains(timeout) {
                throw HookConfigError.invalid("hook \(id) 的 timeoutSeconds 必须在 1...600")
            }
            if let matcher = hook.matcher, matcher.count > 200 {
                throw HookConfigError.invalid("hook \(id) 的 matcher 过长")
            }
        }
    }

    /// 全局开关关闭时直接返回空(不读取工作区配置)。
    public func matchingHooks(
        for trigger: HookTrigger,
        globallyEnabled: Bool
    ) throws -> [HookDefinition] {
        guard globallyEnabled else { return [] }
        let config = try load()
        guard config.enabled else { return [] }
        return config.hooks.filter { hook in
            hook.enabled && Self.matches(
                hookEvent: hook.event,
                triggerEvent: trigger.event,
                matcher: hook.matcher,
                subjects: trigger.subjects
            )
        }
    }

    public static func matches(
        hookEvent: String,
        triggerEvent: HookEvent,
        matcher: String?,
        subjects: [String]
    ) -> Bool {
        guard hookEvent.trimmingCharacters(in: .whitespacesAndNewlines) == triggerEvent.rawValue else {
            return false
        }
        let pattern = matcher?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if pattern.isEmpty || pattern == "*" { return true }
        guard !subjects.isEmpty else { return false }
        return subjects.contains { glob(pattern, matches: $0) }
    }

    /// 轻量 glob:* 匹配非 / 字符,** 匹配任意;用于 tool 名、工作区相对路径、分支名。
    public static func glob(_ pattern: String, matches value: String) -> Bool {
        if pattern == "*" { return true }
        var regex = "^"
        let chars = Array(pattern)
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "*" {
                if index + 1 < chars.count, chars[index + 1] == "*" {
                    if index + 2 < chars.count, chars[index + 2] == "/" {
                        regex += "(?:.*/)?"
                        index += 3
                        continue
                    }
                    regex += ".*"
                    index += 2
                    continue
                }
                regex += "[^/]*"
                index += 1
                continue
            }
            if char == "?" {
                regex += "[^/]"
                index += 1
                continue
            }
            regex += NSRegularExpression.escapedPattern(for: String(char))
            index += 1
        }
        regex += "$"
        guard let expression = try? NSRegularExpression(pattern: regex) else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.firstMatch(in: value, range: range) != nil
    }
}
