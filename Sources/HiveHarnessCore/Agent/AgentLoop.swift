import Foundation

/// 单轮工具调用轨迹(对齐原版 trace)
public struct ToolTrace: Sendable, Equatable {
    public let tool: String
    public let arguments: String
    public let result: String
    /// 产出文件路径(UI 可点击打开)
    public let files: [String]
    /// 文件变更快照(用于 diff 提示)
    public let changes: [FileChange]

    public init(
        tool: String,
        arguments: String,
        result: String,
        files: [String] = [],
        changes: [FileChange] = []
    ) {
        self.tool = tool
        self.arguments = arguments
        self.result = result
        self.files = files
        self.changes = changes
    }
}

/// Agent 调用结果(对齐原版 invoke 返回值)
public struct AgentResult: Sendable, Equatable {
    public let success: Bool
    public let persona: String
    public let reply: String
    public let memories: [MemoryItem]
    public let engine: String
    public let trace: [ToolTrace]
    /// 实际成功响应的模型 id(回退后可能不是首选)
    public let activeModel: String
    /// 本轮 token 用量(模型未返回 usage 时为估算值)
    public let usage: LLMUsage
    /// 本轮模型调用轮数(含工具循环)
    public let modelCalls: Int
    /// 最后一次模型调用的真实 usage(用于上下文占用显示)
    public let lastUsage: LLMUsage
    /// COST-2: 本次运行实际累计成本(仅 cost.enabled 时);含切换/回退多模型的实际花费
    public let costUSD: Double?
    /// COST-2: 本次运行所有模型调用均有价格(未定价模型为 false)
    public let costPriced: Bool?

    public init(
        success: Bool,
        persona: String,
        reply: String,
        memories: [MemoryItem],
        engine: String,
        trace: [ToolTrace],
        activeModel: String = "",
        usage: LLMUsage = .zero,
        modelCalls: Int = 1,
        lastUsage: LLMUsage = .zero,
        costUSD: Double? = nil,
        costPriced: Bool? = nil
    ) {
        self.success = success
        self.persona = persona
        self.reply = reply
        self.memories = memories
        self.engine = engine
        self.trace = trace
        self.activeModel = activeModel
        self.usage = usage
        self.modelCalls = modelCalls
        self.lastUsage = lastUsage
        self.costUSD = costUSD
        self.costPriced = costPriced
    }
}

/// 流式事件(UI 直接消费)
public enum AgentStreamEvent: Sendable {
    /// 回复文本增量
    case chunk(String)
    /// 工具调用轨迹
    case toolCalled(ToolTrace)
    /// 任务计划变更(UI 实时更新)
    case planUpdated(TaskPlan)
    /// 上下文用量/压缩状态更新
    case contextUpdated(SessionContextState)
    /// 本地回退(无 API Key)
    case fallback(String)
    /// 工具轮次上限
    case limitReached(String)
    /// 结束(携带完整结果,落盘后发出)
    case finished(AgentResult)
}

/// 传统工具循环 Agent(对齐原版 `app/agent/loop.py`)。
/// 核心流程:注入人格 + 长期记忆 -> 循环调用 LLM -> 有工具调用则执行并回填,直到模型直接回复或达到轮次上限。
///
/// 调用路径统一为四步,`invoke` 与 `stream` 只是最后一步的呈现方式不同:
/// 1. `prepareSession` 恢复历史、追加用户消息、检索记忆、构建系统提示词;
/// 2. `makeRunMode` 解析客户端(含无 Key 本地回退)并装配工具注册表;
/// 3. `runToolLoop` 执行模型/工具循环(流式或非流式);
/// 4. `persist` 落盘历史、聊天记录与自动记忆。

/// COST-2: 单次运行内累计实际成本与计费模型;供 runToolLoop 写入并让 finalization/runner 使用。
final class RunCostAccumulator: @unchecked Sendable {
    var enabled = false
    var costUSD = 0.0
    var allPriced = true
    var billingModel = ""
}

public actor AgentLoop {
    private let store: SQLiteStore
    private let config: AppConfig
    private let keychain: any KeychainStoring
    private let personas: PersonaStore
    private let workspace: URL
    /// 测试注入:固定客户端(优先于 config 构建)
    private let clientOverride: (any LLMClient)?
    /// 测试注入:固定工具集(nil 时按 workspace/persona 构建内置工具)
    private let toolsOverride: [any Tool]?
    /// 审批回调(由平台壳注入);nil 时外部写入/执行一律拒绝
    private let approvalHandler: ApprovalHandler?
    /// 主动澄清回调(由平台壳注入);nil 时不暴露 ask_user 工具
    private let clarificationHandler: ClarificationHandler?
    /// 主动提问偏好(关闭时不注册工具)
    private let clarificationMode: ClarificationMode
    /// 测试注入:按解析后的模型创建客户端(优先于真实网络客户端)
    private let clientFactory: (@Sendable (ResolvedModel) -> any LLMClient)?
    /// 额外工具(MCP 适配器等),随内置工具一起注册
    private let extraTools: [any Tool]
    /// 可选工具白名单;本地网关用它强制只读工具集。
    private let allowedToolNames: Set<String>?
    /// 文件级 Checkpoint 存储;nil 表示不启用(测试/只读路径可关闭)。
    private let workspaceCheckpointStore: WorkspaceCheckpointStore?
    /// 已启用技能的渐进披露索引(name + description),注入 system prompt
    private let skillCatalog: String
    /// 测试注入:诊断服务(默认 SourceKit-LSP)
    private let diagnosticsService: DiagnosticsService?
    /// N10: 成本账本目录(nil 使用默认 App Support/costs)
    private let costLedgerDirectory: URL?
    /// N10b: 可选模型覆盖(用于 Eval A/B/重跑;匹配 ResolvedModel.id 或 model.model)
    private let modelOverride: String?
    /// N11a: 产物台账目录;nil 表示不记录产物
    private let artifactLedgerDirectory: URL?

    /// 用户消息达到此长度自动写入长期记忆(对齐原版 12)
    private let autoMemoryThreshold = 12
    private let imageHint = "不要调用 read_file 去读 png/jpg/gif/webp。"

    public init(
        store: SQLiteStore,
        config: AppConfig,
        keychain: any KeychainStoring,
        personas: PersonaStore = PersonaStore(),
        workspace: URL = FileManager.default.temporaryDirectory,
        clientOverride: (any LLMClient)? = nil,
        toolsOverride: [any Tool]? = nil,
        approvalHandler: ApprovalHandler? = nil,
        clarificationHandler: ClarificationHandler? = nil,
        clarificationMode: ClarificationMode = .balanced,
        clientFactory: (@Sendable (ResolvedModel) -> any LLMClient)? = nil,
        extraTools: [any Tool] = [],
        allowedToolNames: Set<String>? = nil,
        workspaceCheckpointStore: WorkspaceCheckpointStore? = nil,
        skillCatalog: String = "",
        diagnosticsService: DiagnosticsService? = nil,
        costLedgerDirectory: URL? = nil,
        modelOverride: String? = nil,
        artifactLedgerDirectory: URL? = nil
    ) {
        self.store = store
        self.config = config
        self.keychain = keychain
        self.personas = personas
        self.workspace = workspace
        self.clientOverride = clientOverride
        self.toolsOverride = toolsOverride
        self.approvalHandler = approvalHandler
        self.clarificationHandler = clarificationHandler
        self.clarificationMode = clarificationMode
        self.clientFactory = clientFactory
        self.extraTools = extraTools
        self.allowedToolNames = allowedToolNames
        self.workspaceCheckpointStore = workspaceCheckpointStore
        self.skillCatalog = skillCatalog
        self.diagnosticsService = diagnosticsService
        self.costLedgerDirectory = costLedgerDirectory
        self.modelOverride = modelOverride
        self.artifactLedgerDirectory = artifactLedgerDirectory
    }

    // MARK: - 会话准备

    /// 一次运行所需的全部会话上下文(准备阶段产出,执行/落盘阶段只读)。
    private struct Session {
        let persona: String
        let threadID: String
        /// 用户输入的原始文本(落聊天记录用)
        let userText: String
        /// 含本轮用户消息的完整历史
        var history: [ChatMessage]
        let memories: [MemoryItem]
        /// 本轮运行标识(绑定任务计划,防止跨轮串写)
        let runID: String
        /// 本轮开始时的任务计划
        let plan: TaskPlan
        /// 稳定前缀(人格/模式/工具规则),放最前面提高前缀缓存命中。
        let systemPrompt: String
        /// 记忆/计划/技能索引等动态内容,放消息末尾,避免污染稳定前缀。
        let dynamicContext: String
    }

    /// 运行模式:真实客户端 + 工具集,或无 Key 本地回退。
    /// 一组按顺序尝试的模型客户端(同一次请求内回退)。
    private struct ModelPool {
        struct Entry {
            let id: String
            let model: ModelConfig
            let client: any LLMClient
        }

        let entries: [Entry]

        var primaryModelID: String { entries.first?.id ?? "" }
        var primaryModelName: String { entries.first?.model.model ?? "" }
        var contextWindow: Int { entries.first?.model.contextWindow ?? 32_768 }
        var maxOutputTokens: Int { entries.first?.model.maxOutputTokens ?? 4_096 }
    }

    private enum RunMode {
        case live(pool: ModelPool, registry: ToolRegistry, specs: [ToolSpec])
        case fallback(reply: String)
    }

    public func defaultPersona() -> String {
        // 优先配置的默认人格;不存在时回退到第一个可用人格
        let configured = config.agent.defaultPersona
        if personas.load(id: configured) != nil {
            return configured
        }
        return personas.defaultPersona()?.id ?? configured
    }

    public func availablePersonas() -> [Persona] {
        personas.listPersonas()
    }

    /// 单次无工具补全(技能复盘、标题生成等内部用途)。
    public func complete(prompt: String, system: String) async throws -> String {
        let registry = ModelRegistry(config: config, keychain: keychain)
        let candidates = try registry.agentCandidates()
        let usable = candidates.filter { $0.provider.isOllama || !$0.apiKey.isEmpty }
        guard let first = usable.first else { throw LLMError.invalidResponse }
        let client = clientFactory?(first) ?? makeClient(for: first)
        let response = try await client.chat(
            messages: [.text(.system, system), .text(.user, prompt)],
            tools: []
        )
        return response.content
    }

    /// 恢复历史、追加用户消息、检索记忆并构建系统提示词。
    private func prepareSession(
        message: String,
        attachments: [FileAttachment] = [],
        persona: String?,
        threadID: String?
    ) -> Session {
        let current = persona ?? defaultPersona()
        let thread = threadID ?? "persona:\(current)"

        var history = (try? store.loadMessages(threadID: thread, persona: current)) ?? []
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        history.append(
            ChatMessage(
                role: .user,
                content: .text(text.isEmpty ? "（空消息）" : text),
                fileAttachments: attachments
            )
        )

        let memories = (try? store.searchMemories(
            query: text.isEmpty ? current : text,
            persona: current,
            topK: 5
        )) ?? []

        // 开启本轮计划:覆盖可能残留的 running 标记(崩溃恢复),
        // runID 只在本次执行内有效,工具写入必须匹配。
        var plan = (try? store.loadTaskPlan(threadID: thread, persona: current)) ?? .empty
        let runID = UUID().uuidString
        plan.runID = runID
        plan.running = true
        try? store.saveTaskPlan(plan, threadID: thread, persona: current)

        let projectRules = config.agent.projectRulesEnabled
            ? ProjectRulesLoader.load(workspace: workspace)
            : .empty
        let repoMapText = RepoIndexService.shared.snapshot(workspace: workspace)
            .renderMap(maxChars: 4_000, maxSymbols: 60)
        return Session(
            persona: current,
            threadID: thread,
            userText: text,
            history: history,
            memories: memories,
            runID: runID,
            plan: plan,
            systemPrompt: buildSystemPrompt(persona: current),
            dynamicContext: buildDynamicContext(
                memories: memories, plan: plan, projectRules: projectRules, repoMapText: repoMapText
            )
        )
    }

    /// 稳定系统前缀:人格、模式、工具规则。动态记忆/计划不放在这里。
    private func buildSystemPrompt(persona: String) -> String {
        let personaPrompt = personas.load(id: persona)?.buildSystemPrompt() ?? config.agent.systemPrompt
        let clarificationSection: String
        if clarificationHandler == nil || clarificationMode.maxQuestions == 0 {
            clarificationSection = ""
        } else {
            let eagerness: String
            switch clarificationMode {
            case .off:
                eagerness = ""
            case .balanced:
                eagerness = "只在关键歧义处提问;能推断就不要问。"
            case .eager:
                eagerness = "在方向不明确时更主动确认;但仍要先尝试推断,不要问低价值问题。"
            }
            clarificationSection = """

            [主动澄清]
            当关键信息缺失,且不同选择会显著改变方案时,调用 ask_user 向用户提问。
            - 先尝试从上下文、记忆和工具结果推断。
            - \(eagerness)
            - 每轮最多 \(clarificationMode.maxQuestions) 个问题;不要用提问替代执行,也不要问“是否继续”这类低价值问题。
            - 优先给 2-4 个具体选项,可标记 recommended;始终允许用户自由补充。
            - 说明为什么需要这个信息,以及不同选择的影响。
            - 用户跳过后,采用最保守、可逆的默认方案继续,并明确说明假设。
            """
        }
        let mode = config.agent.workMode
        let pluginSection = mode.allows(tool: "create_plugin")
            ? """

            [插件工坊]
            当用户要求“做一个插件 / 扩展 / 可复用工具 / 技能包”时,调用 create_plugin,
            把名称、用途和具体可复用步骤写清楚;不要直接写文件,也不要执行插件代码。
            """
            : ""
        let webSection = mode.allows(tool: "http_get")
            ? """

            [联网]
            需要实时数据(天气、公共 API、网页/文档)时,先调用 http_get,不要先尝试 run_local_agent 或声称没有联网能力。
            天气示例:https://wttr.in/Yingkou?format=%l:+%c+%t+%w+%h
            只访问公开 http/https;本机/私网地址会被拒绝;网络请求会先请求用户审批。
            """
            : ""
        let subagentSection = mode.allows(tool: "run_subagent")
            ? """

            [子代理]
            独立调研/并行审查可用 run_subagent、run_subagent_cluster、spawn_background_task;
            子代理只读且不递归,结果由你汇总;后台任务不要轮询。
            后台任务会持久化;应用退出时未完成任务会变为“已中断”,由用户手动重试,不会自动消耗 API。
            """
            : ""
        return """
        \(personaPrompt)

        [工作模式]
        \(mode.title):\(mode.detail)

        你是传统工具循环 Agent:需要外部信息时先调用工具,再根据工具结果回答。
        按问题选择必要工具;独立查询可在同一次响应并行调用,结果返回后继续,不要因多工具结束。
        \(imageHint)
        \(subagentSection)
        \(webSection)

        文件工具(list_dir/read_file/glob/grep/read_pdf)可以读取任意本地路径,包括工作区外的绝对路径;不能因为路径在工作区外就声称无法读取。
        查找文件用 glob,搜索内容用 grep,精确修改用 edit_file;不要用 write_file 重写整份文件。
        写入范围由工作模式决定:安全模式只能写工作区,完全控制模式写工作区外会先请求用户审批。
        若用户要求写到桌面或其他目录,在安全模式下将文件写入工作区并说明实际完整路径;在完全控制模式下可以直接写入。

        [任务计划]
        多步骤执行任务开始时使用 todowrite 创建预测任务面板:除当前步骤外,尽量预测接下来几轮要完成的任务。
        每个任务的 round 表示预计轮次(1=本轮,2=下一轮,3=再下一轮);只将当前步骤标为 in_progress,每完成一个步骤就更新。
        验证后才标为 completed。中断或失败时保留未完成状态,不要虚报完成;简单问答不需要计划。
        用户可以在执行中实时修改任务面板。以最新计划与 revision 为准,不要删除或回退用户新增/修改的任务;
        写回已有任务时保留 id 并带上 expectedRevision。若收到 revision 冲突,先 todoread 读取最新计划,合并后再重试。
        若看到“[用户更新了任务面板]”,下一轮立即按用户的新计划调整,不要继续旧步骤。

        \(clarificationSection)

        \(pluginSection)

        [Microsoft Office]
        需要创建/读取 Word、Excel、PowerPoint,或导出 PDF 时,使用 office_create / office_read / office_export_pdf。
        这些工具通过本机 Microsoft Office 自动化执行,仅完全控制模式可用,并会先请求审批。

        [技能]
        需要复用成熟流程(代码审查、会议纪要、调研简报等)时,先用 list_skills 查看索引,再用 run_skill 加载对应指令后执行。
        """
    }

    /// 动态上下文放在消息末尾;前缀(稳定系统 + 历史)可被自动缓存。
    private func buildDynamicContext(
        memories: [MemoryItem],
        plan: TaskPlan,
        projectRules: ProjectRulesSnapshot = .empty,
        repoMapText: String = ""
    ) -> String {
        var sections: [String] = []
        if let rulesText = projectRules.promptSection {
            sections.append(rulesText)
        }
        if !repoMapText.isEmpty {
            sections.append(repoMapText)
        }
        let memoryText = memories.isEmpty
            ? "暂无长期记忆。"
            : memories.map { "- \($0.content)" }.joined(separator: "\n")
        sections.append("[长期记忆]\n\(memoryText)")
        if !skillCatalog.isEmpty {
            sections.append("[技能索引]\n\(skillCatalog)")
        }
        let planText = plan.promptText
        if !planText.isEmpty {
            sections.append(planText)
        }
        return sections.joined(separator: "\n\n")
    }

    // MARK: - 客户端与工具装配

    /// 解析客户端:测试注入 > Ollama > OpenAI 兼容;无 Key 时返回本地回退。
    private func makeRunMode(session: Session, recorder: RunRecorder?) -> RunMode {
        let (registry, specs) = makeToolRegistry(session: session, recorder: recorder)

        // 测试注入:单客户端,保持既有测试路径
        if let clientOverride {
            let model = ModelConfig(
                id: "override",
                provider: "override",
                model: config.llm.model,
                contextWindow: config.llm.contextWindow,
                maxOutputTokens: config.llm.maxOutputTokens,
                temperature: config.llm.temperature
            )
            let pool = ModelPool(entries: [
                ModelPool.Entry(id: config.llm.model, model: model, client: clientOverride)
            ])
            return .live(pool: pool, registry: registry, specs: specs)
        }

        let modelRegistry = ModelRegistry(config: config, keychain: keychain)
        var candidates: [ResolvedModel]
        do {
            candidates = try modelRegistry.agentCandidates()
        } catch {
            return .fallback(reply: localFallbackReply(session))
        }
        if let requested = modelOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !requested.isEmpty {
            let matched = candidates.filter { $0.id == requested || $0.model.model == requested }
            guard !matched.isEmpty else {
                return .fallback(reply: "模型覆盖不可用: \(requested) 不在默认 Agent 模型组或未启用,请使用配置中的模型 id。")
            }
            candidates = matched
        }
        // COST-2: switch 模式下把降级模型加入候选池(不在默认组时通过 ModelRegistry 解析)。
        if config.cost.enabled, config.cost.onBudgetExceeded.lowercased() == "switch",
           let rawFallback = config.cost.fallbackModelID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawFallback.isEmpty {
            let alreadyPresent = candidates.contains { $0.id == rawFallback || $0.model.model == rawFallback }
            if !alreadyPresent {
                let key = config.models.first { $0.key == rawFallback || $0.value.model == rawFallback }?.key ?? rawFallback
                if let resolved = try? modelRegistry.resolve(modelID: key), resolved.provider.enabled, resolved.model.enabled {
                    candidates.append(resolved)
                }
            }
        }
        // 没有 Key 且不是 Ollama 的候选跳过;全部跳过则本地回退
        let usable = candidates.filter { $0.provider.isOllama || !$0.apiKey.isEmpty }
        guard !usable.isEmpty else {
            return .fallback(reply: localFallbackReply(session))
        }
        let entries = usable.map { resolved in
            ModelPool.Entry(
                id: resolved.id,
                model: resolved.model,
                client: clientFactory?(resolved) ?? makeClient(for: resolved)
            )
        }
        return .live(pool: ModelPool(entries: entries), registry: registry, specs: specs)
    }

    private func makeClient(for resolved: ResolvedModel) -> any LLMClient {
        if resolved.provider.isOllama {
            return LocalOllamaClient(
                model: resolved.model.model,
                temperature: resolved.model.temperature,
                host: resolved.provider.baseURL,
                apiKey: resolved.apiKey
            )
        }
        let isDeepSeek = resolved.model.model.lowercased().contains("deepseek")
        let effort = config.agent.reasoningEffort
        let supportsReasoning = ModelContextResolver.supportsReasoningEffort(
            for: resolved.model.model
        )
        let reasoning = supportsReasoning
            ? (isDeepSeek ? effort.deepSeekValue : effort.apiValue)
            : nil
        let thinking = isDeepSeek ? (effort != .off) : nil
        switch resolved.provider.effectiveAPIFormat {
        case .chatCompletions:
            return OpenAICompatibleClient(
                baseURL: resolved.provider.baseURL,
                apiKey: resolved.apiKey,
                model: resolved.model.model,
                temperature: resolved.model.temperature,
                reasoningEffort: reasoning,
                thinkingEnabled: thinking
            )
        case .responses:
            return ResponsesAPIClient(
                baseURL: resolved.provider.baseURL,
                apiKey: resolved.apiKey,
                model: resolved.model.model,
                temperature: resolved.model.temperature,
                reasoningEffort: reasoning,
                thinkingEnabled: thinking,
                maxOutputTokens: resolved.model.maxOutputTokens
            )
        case .anthropicMessages:
            return AnthropicAPIClient(
                baseURL: resolved.provider.baseURL,
                apiKey: resolved.apiKey,
                model: resolved.model.model,
                temperature: resolved.model.temperature,
                reasoningEffort: reasoning,
                thinkingEnabled: thinking,
                maxOutputTokens: resolved.model.maxOutputTokens
            )
        }
    }

    private func localFallbackReply(_ session: Session) -> String {
        let lastUser = session.history.last(where: { $0.role == .user })?.content.plainText ?? ""
        return """
        [\(session.persona)] 已收到:\(lastUser)
        当前运行传统 Agent 循环。未配置主模型 API Key,因此使用本地回退回复。
        """
    }

    private func makeToolRegistry(session: Session, recorder: RunRecorder? = nil) -> (ToolRegistry, [ToolSpec]) {
        let tools = toolsOverride ?? buildDefaultTools(session: session, recorder: recorder)
        // 同时应用工作模式与可选白名单;未允许的工具根本不注册,防止模型幻觉调用。
        let allowedTools = tools.filter { tool in
            config.agent.workMode.allows(tool: tool.name)
                && (allowedToolNames?.contains(tool.name) ?? true)
        }
        let registry = ToolRegistry()
        for tool in allowedTools {
            registry.register(tool)
        }
        // 只把当前模式允许、且与问题相关的工具暴露给模型;执行阶段还会再校验一次
        let allowedSpecs = allowedTools.map(\.spec)
        let selectorQuery = session.history
            .filter { $0.role == .user }
            .map(\.content.plainText)
            .joined(separator: "\n")
        let specs = ToolSelector.select(
            specs: allowedSpecs,
            query: selectorQuery,
            mode: config.agent.workMode
        )
        return (registry, specs)
    }

    /// 内置工具集(绑定当前人格、工作区、会话与运行标识)
    private func buildDefaultTools(session: Session, recorder: RunRecorder? = nil) -> [any Tool] {
        let policy = FileAccessPolicy(mode: config.agent.workMode, approval: approvalHandler)
        var tools: [any Tool] = [
            BuiltinTools.ListDirTool(workspace: workspace, policy: policy),
            BuiltinTools.ReadFileTool(workspace: workspace, policy: policy),
            BuiltinTools.WriteFileTool(workspace: workspace, policy: policy),
            GlobTool(workspace: workspace, policy: policy),
            GrepTool(workspace: workspace, policy: policy),
            RepoMapTool(workspace: workspace),
            SymbolSearchTool(workspace: workspace),
            DiagnosticsTool(workspace: workspace, service: diagnosticsService ?? DiagnosticsService()),
            BrowserOpenTool(workspace: workspace, globallyEnabled: config.agent.browserEnabled),
            BrowserInteractTool(workspace: workspace, globallyEnabled: config.agent.browserEnabled),
            EditFileTool(workspace: workspace, policy: policy),
            ReadPDFTool(workspace: workspace, policy: policy),
            WebSearchTool(),
            BuiltinTools.SearchMemoryTool(store: store, persona: session.persona),
            BuiltinTools.AddMemoryTool(
                store: store,
                persona: session.persona,
                threadID: session.threadID
            ),
            TaskPlanTools.TodoWriteTool(
                store: store,
                threadID: session.threadID,
                persona: session.persona,
                runID: session.runID
            ),
            TaskPlanTools.TodoReadTool(
                store: store,
                threadID: session.threadID,
                persona: session.persona
            ),
            HTTPGetTool(),
        ]
        if let clarificationHandler, clarificationMode.maxQuestions > 0 {
            tools.append(
                AskUserTool(
                    handler: clarificationHandler,
                    gate: ClarificationGate(maxQuestions: clarificationMode.maxQuestions)
                )
            )
        }
        #if os(macOS)
        tools.append(BuiltinTools.RunLocalAgentTool())
        tools.append(ShellTool(workspace: workspace))
        // 策略型工具(policy-gated)在工具内部请求审批;这里包装 approvalHandler 以把审批写入运行台账。
        func auditedApproval(_ toolName: String) -> ApprovalHandler? {
            guard let approvalHandler else { return nil }
            guard let recorder else { return approvalHandler }
            return { request in
                let decision = await approvalHandler(request)
                recorder.add(
                    .approval,
                    title: toolName,
                    detail: request.detail,
                    ok: decision != .reject,
                    metadata: ["decision": decision.rawValue, "subject": request.subject ?? ""]
                )
                return decision
            }
        }
        tools.append(RunCommandTool(workspace: workspace, approval: auditedApproval("run_command")))
        tools.append(GitWorkflowTool(workspace: workspace, approval: auditedApproval("git_workflow")))
        tools.append(OfficeReadTool(workspace: workspace))
        tools.append(OfficeCreateTool(workspace: workspace))
        tools.append(OfficeExportPDFTool(workspace: workspace))
        #endif
        // Beta 实用工具（可开关）：纯本地/只读计算与文本处理；默认开启，可在 设置 → 工具 关闭。
        let toolSettings = config.tools
        let utilityTools: [any Tool] = [
            CalculatorTool(),
            JSONQueryTool(workspace: workspace, policy: policy),
            DateTimeTool(),
            HashTextTool(workspace: workspace, policy: policy),
            DiffTextTool(workspace: workspace, policy: policy),
            RegexTool(workspace: workspace, policy: policy),
        ]
        for tool in utilityTools where toolSettings.isUtilityEnabled(tool.name) {
            tools.append(tool)
        }
        // 可选在线增强（默认关闭；数据会发给所选 provider；Key 只从 Keychain 读取，不入 config/日志）。
        if toolSettings.onlineEnabled, ["jina", "tavily"].contains(toolSettings.onlineProvider.lowercased()) {
            let provider = toolSettings.normalizedProvider
            let onlineKey = (try? keychain.string(forKey: ToolSettings.onlineKeychainKey(provider: provider))) ?? ""
            // 只允许 provider 官方固定端点（忽略 config.tools.onlineEndpoint，防止自定义端点带走 Key）。
            tools.append(WebExtractTool(
                provider: provider, apiKey: onlineKey, endpoint: ""
            ))
            if provider == "tavily" {
                tools.append(OnlineSearchTool(apiKey: onlineKey, endpoint: ""))
            }
        }
        tools.append(contentsOf: extraTools)
        return tools
    }

    // MARK: - 主入口

    public func invoke(
        message: String,
        attachments: [FileAttachment] = [],
        persona: String? = nil,
        threadID: String? = nil
    ) async throws -> AgentResult {
        let session = prepareSession(
            message: message,
            attachments: attachments,
            persona: persona,
            threadID: threadID
        )
        defer { endRun(session) }
        let recorder = RunRecorder(threadID: session.threadID, persona: session.persona)
        recorder.add(.started, title: "开始", detail: session.userText)
        // 运行中先落盘 running 记录;应用崩溃/被杀时启动恢复可标记 interrupted。
        try? store.saveRun(recorder.snapshot(status: .running, model: ""))
        let transcript = TurnTranscriptBuffer()
        let runStore = store
        recorder.onEvent = { [weak recorder] _ in
            guard let recorder else { return }
            try? runStore.saveRun(recorder.snapshot(status: .running, model: ""))
        }
        let promptTokens = TokenEstimator.estimate(session.userText)

        do {
            switch makeRunMode(session: session, recorder: recorder) {
            case .fallback(let reply):
                recorder.add(.finished, title: "本地回退", detail: reply)
                persist(session, reply: reply, traces: [], transcript: transcript.value)
                finishPlanAfterSuccess(session)
                try? store.saveRun(recorder.snapshot(
                    status: .completed,
                    model: "local-fallback",
                    replyPreview: reply,
                    promptTokens: promptTokens,
                    completionTokens: TokenEstimator.estimate(reply)
                ))
                return AgentResult(
                    success: true,
                    persona: session.persona,
                    reply: reply,
                    memories: session.memories,
                    engine: "local-fallback",
                    trace: [],
                    activeModel: "local-fallback",
                    modelCalls: 0
                )
            case let .live(pool, registry, specs):
                let costState = RunCostAccumulator()
                let (reply, traces, engine, activeModel, usage, modelCalls, lastUsage) = try await runToolLoop(
                    session: session,
                    pool: pool,
                    registry: registry,
                    specs: specs,
                    yield: nil,
                    recorder: recorder,
                    transcript: transcript,
                    costState: costState
                )
                persist(session, reply: reply, traces: traces, transcript: transcript.value)
                finishPlanAfterSuccess(session)
                recorder.add(
                    .finished,
                    title: "完成",
                    detail: reply,
                    metadata: ["engine": engine, "tools": String(traces.count)]
                )
                try? store.saveRun(recorder.snapshot(
                    status: .completed,
                    model: activeModel,
                    replyPreview: reply,
                    promptTokens: usage.promptTokens > 0 ? usage.promptTokens : promptTokens,
                    completionTokens: usage.completionTokens > 0
                        ? usage.completionTokens
                        : TokenEstimator.estimate(reply)
                ))
                recordRunCost(
                    recorderID: recorder.id, threadID: session.threadID, persona: session.persona,
                    model: costState.billingModel.isEmpty ? activeModel : costState.billingModel, engine: engine, usage: usage,
                    costOverride: costState.enabled ? costState.costUSD : nil,
                    pricedOverride: costState.enabled ? costState.allPriced : nil
                )
                recordRunArtifacts(
                    runID: recorder.id, threadID: session.threadID, persona: session.persona, traces: traces
                )
                return AgentResult(
                    success: true,
                    persona: session.persona,
                    reply: reply,
                    memories: session.memories,
                    engine: engine,
                    trace: traces,
                    activeModel: activeModel,
                    usage: usage,
                    modelCalls: modelCalls,
                    lastUsage: lastUsage,
                    costUSD: costState.enabled ? costState.costUSD : nil,
                    costPriced: costState.enabled ? costState.allPriced : nil
                )
            }
        } catch {
            recorder.add(.error, title: "失败", detail: error.localizedDescription, ok: false)
            persistFailure(session, partialReply: nil, transcript: transcript.value)
            try? store.saveRun(recorder.snapshot(status: .failed, model: ""))
            throw error
        }
    }

    // MARK: - 流式入口

    /// 流式调用:逐块产出文本增量,工具调用与结束状态以事件形式发出。
    public func stream(
        message: String,
        attachments: [FileAttachment] = [],
        persona: String? = nil,
        threadID: String? = nil
    ) -> AsyncThrowingStream<AgentStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.runStreaming(
                        message: message,
                        attachments: attachments,
                        persona: persona,
                        threadID: threadID
                    ) { event in
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runStreaming(
        message: String,
        attachments: [FileAttachment] = [],
        persona: String?,
        threadID: String?,
        yield: @escaping @Sendable (AgentStreamEvent) -> Void
    ) async throws {
        let session = prepareSession(
            message: message,
            attachments: attachments,
            persona: persona,
            threadID: threadID
        )
        defer { endRun(session) }
        let recorder = RunRecorder(threadID: session.threadID, persona: session.persona)
        recorder.add(.started, title: "开始", detail: session.userText)
        try? store.saveRun(recorder.snapshot(status: .running, model: ""))
        let transcript = TurnTranscriptBuffer()
        let runStore = store
        recorder.onEvent = { [weak recorder] _ in
            guard let recorder else { return }
            try? runStore.saveRun(recorder.snapshot(status: .running, model: ""))
        }
        let promptTokens = TokenEstimator.estimate(session.userText)
        let streamBuffer = StreamTextBuffer()
        let capture: @Sendable (AgentStreamEvent) -> Void = { event in
            if case .chunk(let delta) = event { streamBuffer.append(delta) }
            yield(event)
        }
        if !session.plan.items.isEmpty {
            yield(.planUpdated(session.plan))
        }

        do {
            switch makeRunMode(session: session, recorder: recorder) {
            case .fallback(let reply):
                yield(.fallback(reply))
                persist(session, reply: reply, traces: [], transcript: transcript.value)
                finishPlanAfterSuccess(session)
                endRun(session)
                recorder.add(.finished, title: "本地回退", detail: reply)
                try? store.saveRun(recorder.snapshot(
                    status: .completed,
                    model: "local-fallback",
                    replyPreview: reply,
                    promptTokens: promptTokens,
                    completionTokens: TokenEstimator.estimate(reply)
                ))
                if let plan = currentPlan(session) { yield(.planUpdated(plan)) }
                yield(.finished(AgentResult(
                    success: true,
                    persona: session.persona,
                    reply: reply,
                    memories: session.memories,
                    engine: "local-fallback",
                    trace: [],
                    activeModel: "local-fallback",
                    modelCalls: 0
                )))
            case let .live(pool, registry, specs):
                let costState = RunCostAccumulator()
                let (reply, traces, engine, activeModel, usage, modelCalls, lastUsage) = try await runToolLoop(
                    session: session,
                    pool: pool,
                    registry: registry,
                    specs: specs,
                    yield: capture,
                    recorder: recorder,
                    transcript: transcript,
                    costState: costState
                )
                persist(session, reply: reply, traces: traces, transcript: transcript.value)
                finishPlanAfterSuccess(session)
                endRun(session)
                recorder.add(
                    .finished,
                    title: "完成",
                    detail: reply,
                    metadata: ["engine": engine, "tools": String(traces.count)]
                )
                try? store.saveRun(recorder.snapshot(
                    status: .completed,
                    model: activeModel,
                    replyPreview: reply,
                    promptTokens: usage.promptTokens > 0 ? usage.promptTokens : promptTokens,
                    completionTokens: usage.completionTokens > 0
                        ? usage.completionTokens
                        : TokenEstimator.estimate(reply)
                ))
                recordRunCost(
                    recorderID: recorder.id, threadID: session.threadID, persona: session.persona,
                    model: costState.billingModel.isEmpty ? activeModel : costState.billingModel, engine: engine, usage: usage,
                    costOverride: costState.enabled ? costState.costUSD : nil,
                    pricedOverride: costState.enabled ? costState.allPriced : nil
                )
                recordRunArtifacts(
                    runID: recorder.id, threadID: session.threadID, persona: session.persona, traces: traces
                )
                if let plan = currentPlan(session) { yield(.planUpdated(plan)) }
                yield(.finished(AgentResult(
                    success: true,
                    persona: session.persona,
                    reply: reply,
                    memories: session.memories,
                    engine: engine,
                    trace: traces,
                    activeModel: activeModel,
                    usage: usage,
                    modelCalls: modelCalls,
                    lastUsage: lastUsage,
                    costUSD: costState.enabled ? costState.costUSD : nil,
                    costPriced: costState.enabled ? costState.allPriced : nil
                )))
            }
        } catch {
            recorder.add(.error, title: "失败", detail: error.localizedDescription, ok: false)
            let partial = streamBuffer.value
            persistFailure(session, partialReply: partial, transcript: transcript.value)
            try? store.saveRun(recorder.snapshot(status: .failed, model: "", replyPreview: partial))
            throw error
        }
    }

    // MARK: - 工具循环

    /// 模型/工具循环。`yield == nil` 走非流式 `chat`,`yield != nil` 走流式 `stream`。
    private func runToolLoop(
        session: Session,
        pool: ModelPool,
        registry: ToolRegistry,
        specs: [ToolSpec],
        yield: (@Sendable (AgentStreamEvent) -> Void)?,
        recorder: RunRecorder,
        transcript: TurnTranscriptBuffer,
        costState: RunCostAccumulator
    ) async throws -> (
        reply: String,
        traces: [ToolTrace],
        engine: String,
        activeModel: String,
        usage: LLMUsage,
        modelCalls: Int,
        lastUsage: LLMUsage
    ) {
        guard let primary = pool.entries.first else {
            throw LLMError.invalidResponse
        }
        let streaming = yield != nil
        costState.billingModel = primary.id

        // N3:本轮工具执行前快照工作区文本文件,结束时 diff 落盘;失败/中断也尽量 finalize。
        var checkpointRecorder: WorkspaceCheckpointRecorder?
        if let workspaceCheckpointStore,
           let recorder = try? workspaceCheckpointStore.begin(
            runID: recorder.id,
            threadID: session.threadID,
            persona: session.persona,
            workspace: workspace
           ) {
            checkpointRecorder = recorder
        }
        defer {
            if let checkpointRecorder {
                _ = try? checkpointRecorder.finalize(status: "completed")
            }
        }
        let egressTaint = RunEgressTaint()
        // N10: 成本预算前置门禁;启用时在超限前暂停后续模型调用。
        let costGovernor: CostGovernor? = config.cost.enabled
            ? CostGovernor(configuration: config.cost, ledgerDirectory: costLedgerDirectory)
            : nil
        var runBudgetUSD: Double?
        if let costGovernor {
            costState.enabled = config.cost.enabled
            runBudgetUSD = try costGovernor.remainingBudgetForNewRun(now: Date())
            let budgetText: String
            if let runBudgetUSD {
                budgetText = String(format: "本轮剩余预算 $%.4f(%@)", runBudgetUSD, costGovernor.configuration.period)
            } else {
                budgetText = "预算保护已启用但未设上限;本轮成本将记账"
            }
            recorder.add(.cost, title: "成本预算", detail: budgetText, metadata: [
                "budget_usd": costGovernor.configuration.budgetUSD > 0 ? String(format: "%.6f", costGovernor.configuration.budgetUSD) : "",
                "remaining_usd": runBudgetUSD.map { String(format: "%.6f", $0) } ?? "",
                "period": costGovernor.configuration.period,
            ])
        }
        var runCostUSD = 0.0
        await runHooks(HookTrigger(event: .runStart, subjects: [], detail: session.userText), recorder: recorder)
        var messages: [ChatMessage] = [.text(.system, session.systemPrompt)]
        if !session.dynamicContext.isEmpty,
           let lastUser = session.history.lastIndex(where: { $0.role == .user }) {
            // 动态记忆/计划插在当前用户消息之前,保持最后一条为 user;
            // 稳定系统 + 更早历史仍是可复用前缀。
            messages.append(contentsOf: session.history[..<lastUser])
            messages.append(.text(.system, session.dynamicContext))
            messages.append(contentsOf: session.history[lastUser...])
        } else {
            messages.append(contentsOf: session.history)
        }
        var traces: [ToolTrace] = []
        var lastPlan = session.plan
        var lastContext: SessionContextState?
        var activeModel = primary.id
        var activePool = pool
        var currentClient = primary.client
        var switchedToFallback = false
        var usage = LLMUsage.zero
        var modelCalls = 0
        var lastUsage = LLMUsage.zero

        /// 用户可以在 agent 执行中实时编辑任务面板。每个模型步骤前以及工具
        /// 执行后重新读取存储;有变化就推送 UI,用户编辑还追加一条系统提示,
        /// 让下一轮模型以最新计划为准。
        func syncExternalPlanIfNeeded() {
            guard let latest = currentPlan(session), latest != lastPlan else { return }
            lastPlan = latest
            recorder.add(.plan, title: "任务计划", detail: latest.displayText)
            yield?(.planUpdated(latest))
            if latest.lastEditedBy == .user {
                messages.append(.text(.system, """
                [用户更新了任务面板]
                用户刚刚修改了任务计划,请以以下最新计划为准,不要回退或删除用户编辑:
                \(latest.promptText)
                """))
            }
        }

        let contextManager = ContextManager(
            store: store,
            contextWindow: pool.contextWindow,
            maxOutputTokens: pool.maxOutputTokens
        )

        for round in 0..<max(config.agent.maxRounds, 1) {
            syncExternalPlanIfNeeded()
            // 每次模型调用前检查预算;压缩只影响请求视图,不改动完整历史
            let prepared = try await contextManager.prepare(
                messages: messages,
                tools: specs,
                threadID: session.threadID,
                persona: session.persona,
                model: activeModel,
                client: currentClient,
                memoryReceipts: session.memories.map { MemoryReceipt(memory: $0) }
            )
            if prepared.state != lastContext {
                lastContext = prepared.state
                recorder.add(
                    .context,
                    title: "上下文 \(Int(prepared.state.usagePercent))%",
                    detail: prepared.state.summary,
                    metadata: [
                        "tokens": String(prepared.state.estimatedTokens),
                        "covered": String(prepared.state.coveredCount),
                        "pruned_tools": String(prepared.state.prunedTools),
                    ]
                )
                yield?(.contextUpdated(prepared.state))
            }
            let requestMessages = prepared.messages
            let modelStarted = Date()

            let text: String
            let toolCalls: [ToolCall]
            let callUsage: LLMUsage
            let reasoningContent: String?
            if streaming {
                (text, toolCalls, activeModel, callUsage, reasoningContent) = try await streamWithFallback(
                    pool: activePool,
                    messages: requestMessages,
                    specs: specs,
                    yield: yield
                )
            } else {
                let (response, modelID) = try await chatWithFallback(
                    pool: activePool,
                    messages: requestMessages,
                    specs: specs
                )
                text = response.content
                toolCalls = response.toolCalls
                activeModel = modelID
                reasoningContent = response.reasoningContent
                callUsage = response.usage ?? Self.estimateUsage(
                    messages: requestMessages,
                    completion: text
                )
            }
            usage = usage + callUsage
            lastUsage = callUsage
            modelCalls += 1
            recorder.add(
                .model,
                title: activeModel,
                detail: "第 \(round + 1) 轮",
                durationMs: Int(Date().timeIntervalSince(modelStarted) * 1000),
                metadata: ["round": String(round + 1)]
            )

            if let costGovernor {
                var callPriced: Bool?
                let callCost = costGovernor.costUSD(model: activeModel, usage: callUsage, priced: &callPriced)
                if callPriced == false { costState.allPriced = false }
                runCostUSD += callCost
                costState.costUSD = runCostUSD
                recorder.add(
                    .cost,
                    title: "模型成本",
                    detail: String(format: "%@ · 本轮约 $%.4f · 累计约 $%.4f", activeModel, callCost, runCostUSD),
                    metadata: [
                        "model": activeModel,
                        "call_cost_usd": String(format: "%.6f", callCost),
                        "run_cost_usd": String(format: "%.6f", runCostUSD),
                        "budget_usd": runBudgetUSD.map { String(format: "%.6f", $0) } ?? "",
                    ]
                )
                if let budget = runBudgetUSD, runCostUSD >= budget, !toolCalls.isEmpty {
                    let switchRequested = costGovernor.configuration.onBudgetExceeded.lowercased() == "switch"
                    let fallbackRaw = costGovernor.configuration.fallbackModelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let fallbackEntry = fallbackRaw.isEmpty ? nil : pool.entries.first { $0.id == fallbackRaw || $0.model.model == fallbackRaw }
                    if switchRequested, let fallbackEntry, !switchedToFallback, activeModel != fallbackEntry.id {
                        // COST-2: 自动降级到 fallback 模型继续完成;保留本轮已请求的工具调用,下一轮由降级模型接手。
                        let switchNote = String(format: "已达到本轮成本预算(累计约 $%.4f / 预算 $%.4f);已自动切换降级模型 %@(原模型 %@)继续完成任务。", runCostUSD, budget, fallbackEntry.id, activeModel)
                        recorder.add(
                            .cost,
                            title: "成本降级切换",
                            detail: switchNote,
                            ok: true,
                            metadata: [
                                "from_model": activeModel,
                                "to_model": fallbackEntry.id,
                                "run_cost_usd": String(format: "%.6f", runCostUSD),
                                "budget_usd": String(format: "%.6f", budget),
                            ]
                        )
                        activePool = ModelPool(entries: [fallbackEntry])
                        currentClient = fallbackEntry.client
                        activeModel = fallbackEntry.id
                        switchedToFallback = true
                        messages.append(.text(.system, "[成本降级] \(switchNote) 请基于现有工具结果继续完成用户任务,不要再发起无关工具调用;若已可回答请直接给出最终回复。"))
                    } else if switchRequested, switchedToFallback {
                        // 已在降级模型上:允许继续(避免降级后仍在原预算线上立即再次暂停)。
                        recorder.add(
                            .cost,
                            title: "降级模型继续",
                            detail: String(format: "降级模型 %@ 继续执行;累计约 $%.4f(原预算 $%.4f)", activeModel, runCostUSD, budget),
                            metadata: ["model": activeModel, "run_cost_usd": String(format: "%.6f", runCostUSD), "budget_usd": String(format: "%.6f", budget)]
                        )
                    } else {
                        let fallbackHint: String
                        if switchRequested {
                            fallbackHint = fallbackRaw.isEmpty
                                ? " 已配置 switch 但未设置 fallback_model_id,已暂停。"
                                : " 已配置 switch 但找不到可用降级模型 \(fallbackRaw),已暂停。"
                        } else { fallbackHint = "" }
                        let pause = String(format: "已达到本轮成本预算(累计约 $%.4f / 预算 $%.4f),已暂停后续模型调用;本轮请求的 %d 个工具调用尚未执行。可在 设置→成本 调整预算或切换周期后重试。", runCostUSD, budget, toolCalls.count) + fallbackHint
                        recorder.add(
                            .cost,
                            title: "成本预算暂停",
                            detail: pause,
                            ok: false,
                            metadata: ["run_cost_usd": String(format: "%.6f", runCostUSD), "budget_usd": String(format: "%.6f", budget)]
                        )
                        yield?(.limitReached(pause))
                        await runHooks(HookTrigger(event: .runFinish, subjects: [], detail: "budget_paused"), recorder: recorder)
                        return (pause, traces, "budget-paused", activeModel, usage, modelCalls, lastUsage)
                    }
                }
            }

            if toolCalls.isEmpty {
                await runHooks(HookTrigger(event: .runFinish, subjects: [], detail: "completed"), recorder: recorder)
                return (
                    text,
                    traces,
                    streaming ? "tool-stream" : "tool-loop",
                    activeModel,
                    usage,
                    modelCalls,
                    lastUsage
                )
            }

            // 回填 assistant 工具调用消息;同时加入持久 transcript,
            // 下一轮模型可看到自己调用过什么以及工具返回。
            let assistantToolMessage = ChatMessage(
                role: .assistant,
                content: .text(text),
                toolCalls: toolCalls,
                reasoningContent: reasoningContent
            )
            messages.append(assistantToolMessage)
            transcript.append(assistantToolMessage)

            // 逐个执行工具
            for call in toolCalls {
                let (trace, toolMessage) = await execute(
                    call,
                    registry: registry,
                    recorder: recorder,
                    taint: egressTaint
                )
                traces.append(trace)
                yield?(.toolCalled(trace))
                messages.append(toolMessage)
                transcript.append(toolMessage)

                // N6: 工具后 / 文件写入 / Git commit 事件触发工作区 hooks(默认关闭)。
                await runHooks(HookTrigger(event: .toolAfter, subjects: [call.name], detail: trace.result), recorder: recorder)
                if !trace.result.hasPrefix("工具执行失败") {
                    let parsedArgs = Self.parseArguments(call.arguments)
                    var changedPaths: [String] = []
                    for change in trace.changes {
                        if let relative = workspaceRelativePath(change.path), !changedPaths.contains(relative) {
                            changedPaths.append(relative)
                        }
                    }
                    if changedPaths.isEmpty,
                       let rawPath = parsedArgs["path"]?.value as? String,
                       let relative = workspaceRelativePath(rawPath) {
                        changedPaths.append(relative)
                    }
                    if !changedPaths.isEmpty {
                        await runHooks(HookTrigger(event: .fileWrite, subjects: changedPaths, detail: trace.result), recorder: recorder)
                    }
                    if call.name == "git_workflow",
                       (parsedArgs["action"]?.value as? String ?? "").lowercased() == "commit" {
                        let branch = (try? GitWorkflowService(root: workspace).currentBranch()) ?? nil
                        await runHooks(HookTrigger(event: .gitCommit, subjects: branch.map { [$0] } ?? [], detail: trace.result), recorder: recorder)
                    }
                    // N7b: 写入 Swift 后自动诊断,把错误/警告回填给模型(可在后续轮次修复)。
                    if config.agent.autoDiagnosticsEnabled {
                        let swiftPaths = changedPaths.filter { $0.lowercased().hasSuffix(".swift") }
                        if !swiftPaths.isEmpty {
                            let feedback = await runAutoDiagnostics(paths: swiftPaths, recorder: recorder)
                            if let feedback {
                                let message = ChatMessage.text(.system, feedback)
                                messages.append(message)
                                transcript.append(message)
                            }
                        }
                    }
                }

                // todowrite 或用户编辑可能改写计划,实时推给 UI;用户编辑还要注入下一轮。
                syncExternalPlanIfNeeded()
            }
        }

        // 到达轮次上限时不再硬停:让模型基于已有结果做一次无工具总结。
        syncExternalPlanIfNeeded()
        let limitInstruction = "已达到本轮工具轮次上限。请基于已有工具结果给出最终答复,不要再调用工具;如果仍未完成,说明剩余工作和下一步。"
        var finalMessages = messages
        finalMessages.append(.text(.system, limitInstruction))
        let finalStarted = Date()
        do {
            let (response, modelID) = try await chatWithFallback(
                pool: pool,
                messages: finalMessages,
                specs: []
            )
            activeModel = modelID
            let reply = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalText = reply.isEmpty
                ? "工具轮次已达上限,但未能生成总结。请缩小问题范围后重试。"
                : reply
            let finalUsage = response.usage ?? Self.estimateUsage(
                messages: finalMessages,
                completion: finalText
            )
            usage = usage + finalUsage
            lastUsage = finalUsage
            modelCalls += 1
            recorder.add(
                .model,
                title: activeModel,
                detail: "轮次上限后的最终总结",
                durationMs: Int(Date().timeIntervalSince(finalStarted) * 1000),
                metadata: ["final": "true"]
            )
            if streaming {
                yield?(.chunk(finalText))
            }
            await runHooks(HookTrigger(event: .runFinish, subjects: [], detail: "completed"), recorder: recorder)
            return (finalText, traces, "tool-loop-final", activeModel, usage, modelCalls, lastUsage)
        } catch {
            let limitText = "工具调用轮次过多,已停止。请把问题拆小后再试。"
            recorder.add(.error, title: "轮次上限", detail: limitText, ok: false)
            yield?(.limitReached(limitText))
            await runHooks(HookTrigger(event: .runFinish, subjects: [], detail: "limit"), recorder: recorder)
            return (limitText, traces, "tool-loop-limit", activeModel, usage, modelCalls, lastUsage)
        }
    }

    /// 非流式请求:按模型组顺序回退,返回实际成功的模型 id。
    private func chatWithFallback(
        pool: ModelPool,
        messages: [ChatMessage],
        specs: [ToolSpec]
    ) async throws -> (response: LLMResponse, modelID: String) {
        var lastError: Error?
        for entry in pool.entries {
            do {
                let response = try await entry.client.chat(messages: messages, tools: specs)
                return (response, entry.id)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError ?? LLMError.invalidResponse
    }

    /// 流式请求:首个增量产出前失败可切换到下一个模型;已产出内容后失败则原样抛出。
    private func streamWithFallback(
        pool: ModelPool,
        messages: [ChatMessage],
        specs: [ToolSpec],
        yield: (@Sendable (AgentStreamEvent) -> Void)?
    ) async throws -> (
        text: String,
        toolCalls: [ToolCall],
        modelID: String,
        usage: LLMUsage,
        reasoningContent: String?
    ) {
        var lastError: Error?
        for entry in pool.entries {
            var text = ""
            var toolCalls: [ToolCall] = []
            var usage = LLMUsage.zero
            var reasoningContent = ""
            var emitted = false
            do {
                for try await chunk in entry.client.stream(messages: messages, tools: specs) {
                    if Task.isCancelled {
                        throw CancellationError()
                    }
                    text += chunk.delta
                    if let reasoning = chunk.reasoningDelta {
                        reasoningContent += reasoning
                    }
                    if !chunk.delta.isEmpty {
                        emitted = true
                        yield?(.chunk(chunk.delta))
                    }
                    if let calls = chunk.toolCallAccumulator {
                        toolCalls = calls
                    }
                    if let chunkUsage = chunk.usage {
                        usage = usage + chunkUsage
                    }
                }
                if usage.totalTokens == 0 {
                    usage = Self.estimateUsage(messages: messages, completion: text)
                }
                return (
                    text,
                    toolCalls,
                    entry.id,
                    usage,
                    reasoningContent.isEmpty ? nil : reasoningContent
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if emitted { throw error }
                lastError = error
            }
        }
        throw lastError ?? LLMError.invalidResponse
    }

    private static func estimateUsage(messages: [ChatMessage], completion: String) -> LLMUsage {
        let prompt = messages.map(\.content.plainText).joined(separator: "\n")
        return LLMUsage(
            promptTokens: TokenEstimator.estimate(prompt),
            completionTokens: TokenEstimator.estimate(completion),
            estimated: true
        )
    }

    /// 执行单个工具调用,统一产出轨迹与回填消息。
    /// N11a: 将工具产出/修改的文件记入独立产物台账(版本/hash/来源/blob 快照)。
    private func recordRunArtifacts(
        runID: String, threadID: String, persona: String, traces: [ToolTrace]
    ) {
        guard let directory = artifactLedgerDirectory, !traces.isEmpty else { return }
        let ledger = ArtifactLedger(directory: directory)
        var seen = Set<String>()
        for trace in traces {
            var candidates: [String] = trace.files
            candidates.append(contentsOf: trace.changes.map(\.path))
            for raw in candidates {
                let real = WorkspaceCheckpointStore.realPath(raw)
                guard seen.insert(real).inserted else { continue }
                let url = URL(fileURLWithPath: real)
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: real, isDirectory: &isDir), !isDir.boolValue else { continue }
                _ = try? ledger.record(
                    fileURL: url, runID: runID, threadID: threadID, persona: persona,
                    tool: trace.tool, workspace: workspace, source: "tool_output"
                )
            }
        }
    }

    /// N10: 成功/预算暂停的运行写入成本账本(仅在 cost.enabled 时)。
    private func recordRunCost(
        recorderID: String, threadID: String, persona: String,
        model: String, engine: String, usage: LLMUsage,
        costOverride: Double? = nil, pricedOverride: Bool? = nil
    ) {
        guard config.cost.enabled else { return }
        let governor = CostGovernor(configuration: config.cost, ledgerDirectory: costLedgerDirectory)
        _ = try? governor.record(
            runID: recorderID, threadID: threadID, persona: persona,
            model: model, engine: engine, usage: usage,
            costOverride: costOverride, pricedOverride: pricedOverride
        )
    }

    /// browser_interact 审批展示时隐藏 type 步骤的文本(可能包含密码等敏感输入)。
    private static func redactedBrowserArguments(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              var dict = object as? [String: Any],
              var steps = dict["steps"] as? [[String: Any]]
        else { return raw }
        for index in steps.indices {
            if let text = steps[index]["text"] as? String {
                steps[index]["text"] = "*** (\(text.count) chars)"
            }
        }
        dict["steps"] = steps
        guard let redacted = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let text = String(data: redacted, encoding: .utf8)
        else { return raw }
        return text
    }

    /// N7b: 自动诊断。只记录/回填 errors/warnings;服务不可用时静默跳过,不阻塞工具流程。
    private func runAutoDiagnostics(paths: [String], recorder: RunRecorder) async -> String? {
        let urls = Array(paths.prefix(4)).map { workspace.appendingPathComponent($0) }
        let service = diagnosticsService ?? DiagnosticsService()
        let report = await service.diagnose(workspace: workspace, files: urls, timeout: 20)
        guard report.provider != "unavailable", report.provider != "none" else { return nil }
        let ok = report.error == nil && report.errorCount == 0
        recorder.add(
            .diagnostic,
            title: ok ? "自动诊断" : "自动诊断(有错误)",
            detail: report.text(maxItems: 20),
            durationMs: report.durationMs,
            ok: ok,
            metadata: [
                "provider": report.provider,
                "files": String(urls.count),
                "errors": String(report.errorCount),
                "warnings": String(report.warningCount),
            ]
        )
        return report.modelFeedback(maxItems: 12)
    }

    /// N6: 执行匹配的工作区 hooks。全局 hooksEnabled 默认关闭;命令经 RunCommandTool(策略+Seatbelt+审批)。
    private func runHooks(_ trigger: HookTrigger, recorder: RunRecorder) async {
        guard config.agent.hooksEnabled else { return }
        let engine = HookEngine(workspace: workspace)
        let hooks: [HookDefinition]
        do {
            hooks = try engine.matchingHooks(for: trigger, globallyEnabled: true)
        } catch {
            recorder.add(
                .hook,
                title: "hooks 配置无效",
                detail: error.localizedDescription,
                ok: false,
                metadata: ["event": trigger.event.rawValue]
            )
            return
        }
        guard !hooks.isEmpty else { return }
        for hook in hooks {
            let started = Date()
            let approval: ApprovalHandler?
            if let approvalHandler {
                approval = { request in
                    let decision = await approvalHandler(request)
                    recorder.add(
                        .approval,
                        title: "hook:\(hook.id)",
                        detail: request.detail,
                        ok: decision != .reject,
                        metadata: [
                            "decision": decision.rawValue,
                            "hook": hook.id,
                            "event": trigger.event.rawValue,
                        ]
                    )
                    return decision
                }
            } else {
                approval = nil
            }
            let tool = RunCommandTool(workspace: workspace, approval: approval)
            var args: [String: AnyCodable] = ["command": AnyCodable(hook.command)]
            if let timeout = hook.timeoutSeconds {
                args["timeout_seconds"] = AnyCodable(timeout)
            }
            let duration: () -> Int = { Int(Date().timeIntervalSince(started) * 1000) }
            do {
                let result = try await tool.run(arguments: args)
                recorder.add(
                    .hook,
                    title: "hook:\(hook.id)",
                    detail: "\(trigger.event.rawValue) · \(hook.command)\n\(result.text)",
                    durationMs: duration(),
                    ok: !result.isError,
                    metadata: [
                        "hook": hook.id,
                        "event": trigger.event.rawValue,
                        "command": hook.command,
                    ]
                )
            } catch {
                recorder.add(
                    .hook,
                    title: "hook:\(hook.id)",
                    detail: "\(trigger.event.rawValue) · \(hook.command)\n失败: \(error.localizedDescription)",
                    durationMs: duration(),
                    ok: false,
                    metadata: [
                        "hook": hook.id,
                        "event": trigger.event.rawValue,
                        "command": hook.command,
                    ]
                )
            }
        }
    }

    private func workspaceRelativePath(_ path: String) -> String? {
        let root = WorkspaceCheckpointStore.realPath(workspace.path)
        let real = WorkspaceCheckpointStore.realPath(path)
        guard real.hasPrefix(root + "/") else { return nil }
        return String(real.dropFirst(root.count + 1))
    }

    private func execute(
        _ call: ToolCall,
        registry: ToolRegistry,
        recorder: RunRecorder,
        taint: RunEgressTaint
    ) async -> (trace: ToolTrace, message: ChatMessage) {
        let started = Date()
        let mode = config.agent.workMode
        let argumentText = String(call.arguments.prefix(800))

        func record(_ output: (trace: ToolTrace, message: ChatMessage), ok: Bool) {
            recorder.add(
                .tool,
                title: call.name,
                detail: output.trace.result,
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                ok: ok,
                metadata: ["args": argumentText]
            )
        }

        guard mode.allows(tool: call.name) else {
            let output = denied(call, reason: "当前为\(mode.title)模式,不允许执行工具 \(call.name)。")
            record(output, ok: false)
            return output
        }
        if mode.requiresExecutionApproval, WorkMode.requiresExecutionApproval(for: call.name) {
            // N5 taint 外发守卫 + N8 浏览器逐动作审批:不复用租约。
            let alwaysFresh = EgressGuard.alwaysRequiresFreshApproval(tool: call.name)
            let taintFresh = EgressGuard.requiresFreshApproval(tainted: taint.isTainted, tool: call.name)
            let forceFresh = taintFresh || alwaysFresh
            let taintNote: String
            if alwaysFresh {
                taintNote = "\n\n[browser policy] 浏览器动作逐次审批,不复用租约;仅允许 .hive/browser.json allowlist 内的公网地址,所有导航/重定向/子请求经 CDP Fetch 拦截。"
            } else if taintFresh {
                taintNote = "\n\n[taint guard] 本轮已读取不可信网页/搜索内容;为防止提示注入驱动数据外发,本次联网需要重新审批,不复用之前租约。"
            } else {
                taintNote = ""
            }
            let approvalArguments = call.name == "browser_interact"
                ? Self.redactedBrowserArguments(argumentText)
                : argumentText
            let decision = await askApproval(
                .toolExecution,
                detail: "\(call.name)\n\(approvalArguments)\(taintNote)",
                subject: ApprovalTarget.describe(tool: call.name, arguments: call.arguments),
                forcePrompt: forceFresh
            )
            recorder.add(
                .approval,
                title: call.name,
                detail: "工具执行审批" + (forceFresh ? " · taint guard 强制重审" : ""),
                ok: decision != .reject,
                metadata: [
                    "decision": decision.rawValue,
                    "taint": forceFresh ? "1" : "0",
                    "policy": alwaysFresh ? "browser_each_action" : (taintFresh ? "taint" : "lease"),
                ]
            )
            guard decision != .reject else {
                let output = denied(call, reason: "用户拒绝执行工具 \(call.name)。")
                record(output, ok: false)
                return output
            }
        }

        let arguments = Self.parseArguments(call.arguments)
        let isClarification = call.name == "ask_user"
        if isClarification {
            let batch = (arguments["questions"]?.value as? [Any] ?? []).compactMap { raw in
                (raw as? [String: Any])?["question"] as? String
            }
            let question = batch.isEmpty
                ? (arguments["question"]?.value as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                : batch.joined(separator: " / ")
            let context = arguments["context"]?.value as? String ?? ""
            recorder.add(
                .question,
                title: "等待用户回答",
                detail: question,
                metadata: ["context": context, "count": String(max(1, batch.count))]
            )
        }
        var ok = true
        let result: ToolResult
        do {
            result = try await registry.execute(name: call.name, arguments: arguments)
            if result.isError { ok = false }
        } catch {
            ok = false
            result = ToolResult(text: "工具执行失败: \(error.localizedDescription)", isError: true)
        }
        if ok, EgressGuard.isOutboundUntrustedTool(call.name) {
            taint.mark()
        }
        let trace = ToolTrace(
            tool: call.name,
            arguments: call.arguments,
            result: String(result.text.prefix(500)),
            files: result.files.map(\.path),
            changes: result.changes
        )
        let message = ChatMessage(
            role: .tool,
            content: .text(result.text),
            toolCallID: call.id,
            toolName: call.name
        )
        let output = (trace, message)
        record(output, ok: ok)
        if isClarification {
            recorder.add(
                .answer,
                title: "用户回答",
                detail: String(result.text.prefix(500)),
                ok: true
            )
        }
        return output
    }

    private func denied(_ call: ToolCall, reason: String) -> (trace: ToolTrace, message: ChatMessage) {
        let message = ChatMessage(
            role: .tool,
            content: .text(reason),
            toolCallID: call.id,
            toolName: call.name
        )
        return (
            ToolTrace(tool: call.name, arguments: call.arguments, result: reason),
            message
        )
    }

    /// 请求审批;未注入处理器时默认拒绝(安全兜底)。
    private func askApproval(
        _ kind: ApprovalKind,
        detail: String,
        subject: String? = nil,
        forcePrompt: Bool = false
    ) async -> ApprovalDecision {
        guard let approvalHandler else { return .reject }
        return await approvalHandler(
            ApprovalRequest(kind: kind, detail: detail, subject: subject, forcePrompt: forcePrompt)
        )
    }

    // MARK: - 任务计划生命周期

    /// 读取当前计划(不存在或读取失败时返回 nil)。
    private func currentPlan(_ session: Session) -> TaskPlan? {
        try? store.loadTaskPlan(threadID: session.threadID, persona: session.persona)
    }

    /// 结束本轮:仅当计划仍绑定本轮的 runID 时才清除 running。
    private func endRun(_ session: Session) {
        guard var plan = currentPlan(session), plan.runID == session.runID else { return }
        plan.running = false
        try? store.saveTaskPlan(plan, threadID: session.threadID, persona: session.persona)
    }

    /// 成功完成一轮后滚动预测计划:归档完成/取消项,下一轮预测提前。
    /// 只在成功路径调用;失败/取消路径由 endRun 仅清除 running,保留原轮次。
    private func finishPlanAfterSuccess(_ session: Session) {
        guard var plan = currentPlan(session), plan.running, plan.runID == session.runID else { return }
        plan.rolloverAfterCompletedRun()
        try? store.saveTaskPlan(plan, threadID: session.threadID, persona: session.persona)
    }

    // MARK: - 落盘

    /// 保存历史(含工具产出附件)、聊天记录与自动记忆。
    private func persist(
        _ session: Session,
        reply: String,
        traces: [ToolTrace],
        transcript: [ChatMessage] = []
    ) {
        var history = session.history
        history.append(contentsOf: transcript)
        let attachments = traces.flatMap(\.files).map { FileAttachment(path: $0) }
        history.append(
            ChatMessage(
                role: .assistant,
                content: .text(reply),
                fileAttachments: attachments
            )
        )
        // 原始 checkpoint 保留全文;请求预算由 ContextManager 按模型窗口压缩,不再硬截断 40 条。
        try? store.saveMessages(
            threadID: session.threadID,
            persona: session.persona,
            messages: history
        )
        try? store.addChatRecord(persona: session.persona, role: "user", content: session.userText, threadID: session.threadID)
        try? store.addChatRecord(persona: session.persona, role: "assistant", content: reply, threadID: session.threadID)
        if session.userText.count >= autoMemoryThreshold {
            try? store.addMemory(
                persona: session.persona,
                content: session.userText,
                kind: "long_term",
                sourceThread: session.threadID,
                sourceKind: "auto",
                confidence: 0.5,
                status: .pending
            )
        }
    }

    /// 失败/取消/异常时仍保存本轮用户消息与可恢复的 assistant 部分输出。
    /// 若 App 被杀,则 running 运行记录由启动恢复标记 interrupted;用户消息至少已落盘。
    private func persistFailure(
        _ session: Session,
        partialReply: String?,
        transcript: [ChatMessage] = []
    ) {
        var history = session.history
        history.append(contentsOf: transcript)
        let partial = partialReply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !partial.isEmpty {
            history.append(ChatMessage(role: .assistant, content: .text(partial)))
        }
        try? store.saveMessages(
            threadID: session.threadID,
            persona: session.persona,
            messages: history
        )
        try? store.addChatRecord(
            persona: session.persona,
            role: "user",
            content: session.userText,
            threadID: session.threadID
        )
        if !partial.isEmpty {
            try? store.addChatRecord(
                persona: session.persona,
                role: "assistant",
                content: partial,
                threadID: session.threadID
            )
        }
    }

    /// 解析工具参数 JSON(对齐原版 parse_tool_arguments;解析失败回退空参数)
    static func parseArguments(_ raw: String) -> [String: AnyCodable] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: AnyCodable].self, from: data)
        else {
            return [:]
        }
        return decoded
    }
}
