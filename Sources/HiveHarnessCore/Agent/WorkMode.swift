import Foundation

/// 工作模式:决定工具可见性与文件访问边界。
/// - chat:只读(可读任意路径),适合问答/规划
/// - sandbox:可读任意路径,写入限制在工作区,禁止未隔离外部执行
/// - full:完全控制,外部写入与执行需用户审批
public enum WorkMode: String, Codable, Sendable, Equatable, CaseIterable {
    case chat
    case sandbox
    case full

    public var title: String {
        switch self {
        case .chat: return "对话"
        case .sandbox: return "安全"
        case .full: return "完全控制"
        }
    }

    public var detail: String {
        switch self {
        case .chat:
            return "只读:可列目录、读取任意本地路径,禁止写文件与执行外部代码。"
        case .sandbox:
            return "安全:可读任意本地路径,只能写工作区;可在 Seatbelt 沙箱中运行白名单测试/构建命令(run_command),网络默认关闭;禁止 shell/MCP/未隔离的外部执行。"
        case .full:
            return "完全控制:可写工作区外文件、执行本机 Agent,外部写入与执行会请求审批。"
        }
    }

    /// 当前模式是否允许某个工具出现在模型工具列表中(执行阶段还会再校验一次)。
    public func allows(tool name: String) -> Bool {
        // MCP 远程工具统一视为外部执行,只有完全控制模式可用
        if name.hasPrefix("mcp__") { return self == .full }
        switch self {
        case .chat:
            return Self.readOnlyTools.contains(name)
        case .sandbox:
            // run_command 由工作区 Seatbelt 沙箱 + 策略引擎单独约束,不依赖 full 模式。
            return name == "run_command" || !Self.externalExecutionTools.contains(name)
        case .full:
            return true
        }
    }

    /// 该工具执行前是否需要用户审批。
    public static func requiresExecutionApproval(for name: String) -> Bool {
        externalExecutionTools.contains(name) || name.hasPrefix("mcp__")
    }

    /// 允许读取工作区外路径(三种模式一致,对齐上游行为)。
    public var allowsOutsideRead: Bool { true }

    /// 允许写工作区外路径(仅完全控制,且需要审批)。
    public var allowsOutsideWrite: Bool { self == .full }

    /// 需要单次审批的外部执行工具。
    public var requiresExecutionApproval: Bool { self == .full }

    public static let readOnlyTools: Set<String> = [
        "read_file", "list_dir", "glob", "grep", "read_pdf",
        "search_memory", "add_memory", "todowrite", "todoread",
        "list_skills", "run_skill", "ask_user",
        "run_subagent", "run_subagent_cluster", "spawn_background_task",
        "repo_map", "symbol_search", "diagnostics",
        "calc", "json_query", "datetime", "hash_text", "diff_text", "regex",
    ]

    /// 本地网关只读白名单:不写文件、不写记忆/任务面板、不启动子代理、不调用外部执行。
    public static let gatewayReadOnlyTools: Set<String> = [
        "read_file", "list_dir", "glob", "grep", "read_pdf",
        "search_memory", "list_skills", "run_skill",
        "repo_map", "symbol_search",
    ]

    public static let externalExecutionTools: Set<String> = [
        "run_local_agent", "call_mcp", "shell", "http_get", "web_search",
        "office_read", "office_create", "office_export_pdf",
        "browser_open", "browser_interact",
        "web_extract", "online_search",
    ]

    /// 由工具自身做 policy + 审批的受控执行工具(不进入 full-only 外部执行集)。
    public static let policyGatedTools: Set<String> = ["run_command", "git_workflow"]
}

/// 审批类型。
public enum ApprovalKind: String, Codable, Sendable, Equatable {
    case externalWrite
    case toolExecution
    case auxiliaryModel
    case shell

    public var title: String {
        switch self {
        case .externalWrite: return "写入工作区外文件"
        case .toolExecution: return "执行外部工具"
        case .auxiliaryModel: return "调用辅助模型"
        case .shell: return "执行 Shell 命令"
        }
    }
}

/// 一次审批请求(展示给 UI)。
public struct ApprovalRequest: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let kind: ApprovalKind
    public let detail: String
    /// 去重主体:工具名 / 文件路径等。未提供时退回 detail。
    public let subject: String?
    public let createdAt: Date
    /// 为 true 时不复用 10 分钟审批租约,必须重新向用户确认(例如读取不可信网页后的联网)。
    public let forcePrompt: Bool

    public init(
        id: UUID = UUID(),
        kind: ApprovalKind,
        detail: String,
        subject: String? = nil,
        createdAt: Date = Date(),
        forcePrompt: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.detail = detail
        self.subject = subject
        self.createdAt = createdAt
        self.forcePrompt = forcePrompt
    }

    /// “始终允许”去重键:同一工具/同一路径只问一次,与本次参数无关。
    public var key: String {
        let scope = (subject ?? detail)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return "\(kind.rawValue)|\(scope)"
    }
}

public enum ApprovalDecision: String, Sendable, Equatable {
    case once
    case always
    case reject
}

/// 审批回调:由平台壳实现(弹窗/生物认证),Core 只负责等待结果。
public typealias ApprovalHandler = @Sendable (ApprovalRequest) async -> ApprovalDecision
