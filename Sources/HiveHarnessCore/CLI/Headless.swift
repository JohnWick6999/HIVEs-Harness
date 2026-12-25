import Foundation

public enum HeadlessMode: String, Codable, Sendable, CaseIterable {
    /// 只读网关:仅 read/list/glob/grep/PDF/memory search/list_skills/run_skill/repo_map/symbol_search;不暴露写文件/记忆/计划工具,不执行(会话/自动记忆待审条目仍按 AgentLoop 既有行为写入本地 DB)。
    case chat
    /// 受控工作区执行:sandbox 模式——可写工作区、run_command 经策略+Seatbelt;无交互审批时 approval-gated 工具拒绝。
    case sandbox

    public var title: String {
        switch self {
        case .chat: return "只读 (chat)"
        case .sandbox: return "受控工作区 (sandbox)"
        }
    }
}

public enum HeadlessError: Error, LocalizedError, Equatable {
    case emptyMessage
    case workspaceNotFound(String)
    case invalidMode(String)
    case noResult
    case invalidRequest(String)

    public var errorDescription: String? {
        switch self {
        case .emptyMessage: return "message 不能为空"
        case .workspaceNotFound(let path): return "工作区不存在: \(path)"
        case .invalidMode(let mode): return "不支持的 mode: \(mode)(headless 仅支持 chat / sandbox;full 需 UI 审批,不可用)"
        case .noResult: return "Agent 未返回最终结果"
        case .invalidRequest(let reason): return "请求无效: \(reason)"
        }
    }
}

public struct HeadlessRunOutcome: Sendable {
    public let result: AgentResult
    public let threadID: String
    public let mode: HeadlessMode
    public let runID: String?
    /// 按当前价格表估算的成本(即使 cost.enabled 关闭也计算,供调用方展示)。
    public let costUSD: Double?

    public init(
        result: AgentResult, threadID: String, mode: HeadlessMode,
        runID: String? = nil, costUSD: Double? = nil
    ) {
        self.result = result
        self.threadID = threadID
        self.mode = mode
        self.runID = runID
        self.costUSD = costUSD
    }
}

/// JSON 事件/结果编码(CLI --json/--jsonl 与 serve 共用)。
public enum HeadlessJSON {
    public static func usage(_ usage: LLMUsage) -> [String: Any] {
        [
            "prompt_tokens": usage.promptTokens,
            "completion_tokens": usage.completionTokens,
            "total_tokens": usage.totalTokens,
            "cached_tokens": usage.cachedTokens,
            "estimated": usage.estimated,
        ]
    }

    public static func trace(_ trace: ToolTrace) -> [String: Any] {
        [
            "tool": trace.tool,
            "arguments": trace.arguments,
            "result": String(trace.result.prefix(12_000)),
            "files": trace.files,
            "changes": trace.changes.map { change in
                [
                    "path": change.path,
                    "added_lines": change.addedLines,
                    "removed_lines": change.removedLines,
                    "has_changes": change.hasChanges,
                ] as [String: Any]
            },
        ]
    }

    public static func outcome(_ outcome: HeadlessRunOutcome) -> [String: Any] {
        let result = outcome.result
        var object: [String: Any] = [
            "type": "outcome",
            "ok": result.success,
            "reply": result.reply,
            "persona": result.persona,
            "thread_id": outcome.threadID,
            "mode": outcome.mode.rawValue,
            "engine": result.engine,
            "active_model": result.activeModel,
            "model_calls": result.modelCalls,
            "usage": usage(result.usage),
            "last_usage": usage(result.lastUsage),
            "trace": result.trace.map(trace),
        ]
        if let runID = outcome.runID { object["run_id"] = runID }
        if let cost = outcome.costUSD { object["cost_usd"] = cost }
        return object
    }

    /// 单条 JSONL 事件(不含 outcome;结尾由调用方追加 type=outcome)。
    public static func event(_ event: AgentStreamEvent) -> [String: Any]? {
        switch event {
        case .chunk(let delta):
            return ["type": "chunk", "delta": delta]
        case .toolCalled(let trace):
            return ["type": "tool", "tool": trace.tool, "arguments": trace.arguments, "result": String(trace.result.prefix(12_000))]
        case .planUpdated:
            return ["type": "plan"]
        case .contextUpdated(let state):
            return ["type": "context", "estimated_tokens": state.estimatedTokens, "has_bill": state.bill != nil]
        case .fallback(let reply):
            return ["type": "fallback", "message": reply]
        case .limitReached(let text):
            return ["type": "limit", "message": text]
        case .finished(let result):
            return [
                "type": "finished",
                "ok": result.success,
                "reply": result.reply,
                "engine": result.engine,
                "active_model": result.activeModel,
                "model_calls": result.modelCalls,
                "usage": usage(result.usage),
                "trace": result.trace.map(trace),
            ]
        }
    }

    public static func error(_ message: String, type: String = "error") -> [String: Any] {
        ["type": type, "message": message]
    }

    public static func line(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        return text
    }
}

/// 无 UI 的 Agent 运行器:复用 AgentLoop / 运行台账 / 工作区策略 / checkpoints。
public struct HeadlessRunner: Sendable {
    public let workspace: URL
    public let mode: HeadlessMode
    public let dataDirectory: URL
    public let configURL: URL
    public let clientOverride: (any LLMClient)?
    public let approvalHandler: ApprovalHandler?
    public let keychain: any KeychainStoring
    /// N10b: 可选模型覆盖(Eval A/B/重跑);nil 使用配置默认模型组
    public let modelOverride: String?

    public static func defaultDataDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness", isDirectory: true)
    }

    public init(
        workspace: URL,
        mode: HeadlessMode,
        dataDirectory: URL? = nil,
        configURL: URL? = nil,
        clientOverride: (any LLMClient)? = nil,
        approvalHandler: ApprovalHandler? = nil,
        keychain: any KeychainStoring = KeychainStore(service: "com.hiveharness.app"),
        modelOverride: String? = nil
    ) {
        self.workspace = workspace.standardizedFileURL
        self.mode = mode
        let data = dataDirectory?.standardizedFileURL ?? Self.defaultDataDirectory()
        self.dataDirectory = data
        self.configURL = configURL ?? data.appendingPathComponent("config.json")
        self.clientOverride = clientOverride
        self.approvalHandler = approvalHandler
        self.keychain = keychain
        self.modelOverride = modelOverride
    }

    public var isReadOnly: Bool { mode == .chat }

    /// 运行一次 headless Agent。事件通过 onEvent 实时回调;最终 result 同时由返回值给出。
    public func run(
        message: String,
        persona: String? = nil,
        threadID: String? = nil,
        maxRounds: Int? = nil,
        onEvent: (@Sendable (AgentStreamEvent) -> Void)? = nil
    ) async throws -> HeadlessRunOutcome {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw HeadlessError.emptyMessage }
        guard FileManager.default.fileExists(atPath: workspace.path) else {
            throw HeadlessError.workspaceNotFound(workspace.path)
        }
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        var config = ConfigStore(fileURL: configURL).load().normalized()
        if let override = modelOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            let known = config.models.keys.contains(override) || config.models.values.contains { $0.model == override }
            guard known else { throw HeadlessError.invalidRequest("未知模型覆盖: \(override)") }
        }
        config.agent.workMode = mode == .chat ? .chat : .sandbox
        config.agent.clarificationMode = .off
        config.agent.autoEvolveSkills = false
        if let maxRounds {
            config.agent.maxRounds = min(40, max(1, maxRounds))
        }
        let store = try SQLiteStore(path: dataDirectory.appendingPathComponent("agent.db").path)
        let thread = (threadID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? threadID!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "cli_\(UUID().uuidString.lowercased())"
        let checkpoint: WorkspaceCheckpointStore? = mode == .sandbox
            ? WorkspaceCheckpointStore(retentionLimit: config.agent.checkpointRetentionLimit)
            : nil
        let loop = AgentLoop(
            store: store,
            config: config,
            keychain: keychain,
            personas: PersonaStore(),
            workspace: workspace,
            clientOverride: clientOverride,
            approvalHandler: approvalHandler,
            clarificationMode: .off,
            allowedToolNames: mode == .chat ? WorkMode.gatewayReadOnlyTools : nil,
            workspaceCheckpointStore: checkpoint,
            skillCatalog: "",
            costLedgerDirectory: dataDirectory.appendingPathComponent("costs", isDirectory: true),
            modelOverride: modelOverride,
            artifactLedgerDirectory: dataDirectory.appendingPathComponent("artifacts", isDirectory: true)
        )
        var finalResult: AgentResult?
        do {
            let eventStream = await loop.stream(message: trimmed, persona: persona, threadID: thread)
            for try await event in eventStream {
                if case .finished(let result) = event {
                    finalResult = result
                }
                onEvent?(event)
            }
        } catch {
            throw error
        }
        guard let finalResult else { throw HeadlessError.noResult }
        let latestRun = (try? store.listRuns(threadID: thread, persona: finalResult.persona, limit: 1))?.first
        // COST-2: 优先使用运行内实际累计成本(含降级切换/多模型);未启用成本时仍估算展示。
        let cost = finalResult.costUSD ?? CostGovernor(configuration: config.cost).costUSD(
            model: finalResult.activeModel, usage: finalResult.usage
        )
        return HeadlessRunOutcome(
            result: finalResult,
            threadID: thread,
            mode: mode,
            runID: latestRun?.id,
            costUSD: cost
        )
    }
}
