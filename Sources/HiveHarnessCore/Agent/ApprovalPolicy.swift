import Foundation

/// 审批租约：把“始终允许”限定为一段时间与一个明确目标。
/// 租约只存在内存中，不跨 App 重启；切换工作模式或会话时必须清空。
public struct ApprovalLeaseStore: Sendable {
    public private(set) var leases: [String: Date]
    public var defaultDuration: TimeInterval

    public init(
        leases: [String: Date] = [:],
        defaultDuration: TimeInterval = 600
    ) {
        self.leases = leases
        self.defaultDuration = defaultDuration
    }

    public mutating func allow(
        key: String,
        now: Date = Date(),
        duration: TimeInterval? = nil
    ) {
        prune(now: now)
        leases[key] = now.addingTimeInterval(duration ?? defaultDuration)
    }

    public mutating func isAllowed(key: String, now: Date = Date()) -> Bool {
        prune(now: now)
        guard let expiry = leases[key] else { return false }
        return expiry > now
    }

    /// 审批请求级判定:forcePrompt(taint guard)永远不复用租约。
    public mutating func isAllowed(request: ApprovalRequest, now: Date = Date()) -> Bool {
        guard !request.forcePrompt else {
            prune(now: now)
            return false
        }
        return isAllowed(key: request.key, now: now)
    }

    public mutating func removeAll() {
        leases.removeAll()
    }

    public mutating func prune(now: Date = Date()) {
        leases = leases.filter { $0.value > now }
    }
}

/// 把工具调用压缩成一个可审计的审批作用域。
/// 目标不是“所有 shell”，而是具体命令 / HTTP host / 文件路径 / 本地 Agent。
public enum ApprovalTarget {
    public static let leaseDuration: TimeInterval = 600

    public static func describe(tool: String, arguments: String) -> String {
        guard let data = arguments.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return tool }

        switch tool {
        case "shell", "run_command":
            guard let command = object["command"] as? String, !command.isEmpty else { return tool }
            return "\(tool):" + shellScope(command)
        case "http_get":
            guard let raw = object["url"] as? String, let url = URL(string: raw) else { return tool }
            let method = (object["method"] as? String ?? "GET").uppercased()
            return "http_get:\(method):\(url.host?.lowercased() ?? raw)"
        case "run_local_agent":
            let agent = object["agent"] as? String ?? "unknown"
            return "run_local_agent:\(agent)"
        case "write_file", "edit_file", "office_read", "office_create", "office_export_pdf":
            if let path = object["path"] as? String, !path.isEmpty {
                return "\(tool):\(path)"
            }
            return tool
        default:
            return tool
        }
    }

    /// 开发命令允许“可执行文件 + 子命令”复用；删除/脚本/网络等命令保持完整匹配。
    static func shellScope(_ command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let tokens = trimmed
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .map(String.init)
        guard let first = tokens.first else { return trimmed }
        let reusablePrefixes: Set<String> = [
            "git", "swift", "npm", "pnpm", "make", "xcodebuild", "cargo"
        ]
        if reusablePrefixes.contains(first),
           tokens.count > 1,
           !tokens[1].hasPrefix("-") {
            return "\(first) \(tokens[1])"
        }
        return trimmed
    }
}
