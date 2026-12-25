import Foundation

/// N5: 读取不可信外部内容后的外发守卫策略。
public enum EgressGuard {
    /// 会获取不可信外部内容的工具。
    public static let untrustedWebTools: Set<String> = ["http_get", "web_search", "browser_open", "browser_interact", "web_extract", "online_search"]
    /// 外发联网工具;taint 后需要重新审批(不复用租约)。
    public static let outboundWebTools: Set<String> = ["http_get", "web_search", "browser_open", "browser_interact", "web_extract", "online_search"]
    /// 每次动作都必须新鲜审批、永远不复用租约的工具(受控浏览器)。
    public static let alwaysFreshApprovalTools: Set<String> = ["browser_open", "browser_interact"]

    public static func alwaysRequiresFreshApproval(tool: String) -> Bool {
        alwaysFreshApprovalTools.contains(tool)
    }

    public static func isOutboundUntrustedTool(_ tool: String) -> Bool {
        untrustedWebTools.contains(tool)
    }

    /// 本轮已读取不可信网页/搜索内容时,哪些工具需要强制重新审批;浏览器动作始终强制。
    public static func requiresFreshApproval(tainted: Bool, tool: String) -> Bool {
        alwaysRequiresFreshApproval(tool: tool) || (tainted && outboundWebTools.contains(tool))
    }
}

/// 单次 run 的 taint 状态(仅内存,随 run 结束清空)。
public final class RunEgressTaint: @unchecked Sendable {
    private let lock = NSLock()
    private var _tainted = false

    public init() {}

    public var isTainted: Bool {
        lock.lock(); defer { lock.unlock() }
        return _tainted
    }

    public func mark() {
        lock.lock()
        _tainted = true
        lock.unlock()
    }
}
