import Foundation
import LocalAuthentication
import Observation
import HiveHarnessCore

/// 全局应用状态:配置、会话、与核心库的桥接。
@MainActor
@Observable
final class AppState {
    // MARK: - 对外状态

    var messages: [ChatMessage] = []
    var isBusy = false
    var selectedPersona: String
    var config: AppConfig
    var apiKey: String
    var errorMessage: String?
    var lastToolTrace: [ToolTrace] = []
    var lastFileChanges: [FileChange] = []
    /// 当前会话的任务计划(todowrite 实时更新)
    var taskPlan: TaskPlan = .empty
    /// 用户编辑与 Agent 更新发生 revision 冲突时的待决策提示。
    private(set) var taskPlanConflictMessage: String?
    /// 当前会话的上下文用量/压缩状态
    var contextState: SessionContextState = .empty
    var showPluginStudio = false
    var backgroundTasks: [AgentBackgroundTask] = []
    private var backgroundJobs: [String: Task<Void, Never>] = [:]
    var usageStats: UsageStats = .zero
    var lastRunUsage: LLMUsage = .zero
    /// 等待用户处理的审批请求
    var pendingApproval: ApprovalRequest?
    var pendingQuestion: ClarificationRequest?
    /// 当前人格下的会话列表
    var sessions: [SessionRecord] = []
    var archivedSessions: [SessionRecord] = []
    /// 新建但尚未发送消息的会话:只存在于内存,不计入历史。
    private var draftSession: SessionRecord?
    /// 当前会话 id
    var currentThreadID: String = ""
    /// 撤销后回填到输入框的草稿
    var pendingDraft: String?
    /// 已安装技能(内置 + 用户)
    var skills: [Skill] = []
    /// 待审技能提案
    var skillProposals: [SkillProposal] = []
    /// 当前会话的运行日志
    var runs: [RunRecord] = []
    /// 自上次进化以来累计的工具迭代次数(Hermes 风格节流)
    private var toolIterationsSinceEvolution = 0
    /// 本地 OpenAI 兼容网关
    var gatewayRunning = false
    var gatewayPort: Int?
    var gatewayError: String?
    private var gatewayServer: LocalGateway?

    // MARK: - 依赖

    let store: SQLiteStore
    let workspace: URL
    let workspaceService: WorkspaceService
    let mcpDirectory: URL
    let skillsDirectory: URL
    let personasDirectory: URL
    let pluginStudio: PluginAuthoringService
    var pluginProjects: [PluginProject] = []
    private let configStore: ConfigStore
    private let keychain: KeychainStore
    private let personas: PersonaStore
    private let mcpRegistry: MCPRegistry
    let skillStore: SkillStore
    let skillEvolver: SkillEvolver
    private var marketplace: MarketplaceService
    private var marketplaceInstaller: MarketplaceInstaller
    private var marketplaceTokenLoaded = false

    // MARK: - 审批内部状态

    private var approvalContinuation: CheckedContinuation<ApprovalDecision, Never>?
    private var approvalTimeout: Task<Void, Never>?
    private var questionContinuation: CheckedContinuation<ClarificationAnswer, Never>?
    private var questionTimeout: Task<Void, Never>?
    /// 审批租约：工具 + 目标 + 10 分钟有效期；不跨 App 重启，切换模式/会话清空。
    private var approvalLeases = ApprovalLeaseStore(defaultDuration: ApprovalTarget.leaseDuration)

    // MARK: - 本地 Automations (N6b)
    var automationConfiguration: AutomationConfiguration = .disabled
    var automationRuntime: AutomationRuntimeState = .empty
    /// N10: 最近一次成本报表(设置→成本 使用;由账本计算)
    var costReport: CostReport = .empty
    /// N11a: 产物台账(设置→产物台账)
    var artifactRecords: [ArtifactRecord] = []
    var artifactLedgerMessage: String?
    /// N11b: 供应链审计
    var supplyChainReport: SupplyChainAuditReport?
    var supplyChainQuarantine: [SupplyChainQuarantineRecord] = []
    var supplyChainMessage: String?
    /// 应用语言：默认 English；可在首次引导/设置→外观切换。
    var appLanguage: String = L10n.normalized(UserDefaults.standard.string(forKey: L10n.storageKey) ?? L10n.defaultLanguage)
    /// 首次启动引导 + 本机可选账号（非云账号；只存非敏感设置快照）
    var showOnboarding: Bool = false
    var localAccount: LocalAccount?
    var localAccountProfile: LocalAccountProfile?
    var localAccountNotice: String?
    var localAccountAutoSave: Bool = true
    static let onboardingCompletedKey = "hive.onboarding.v1.completed"
    static let localAccountAutoSaveKey = "hive.localAccount.autoSave"
    @ObservationIgnored private var localAccountStore: LocalAccountStore
    /// N12b: worktree 并行团队
    var teamSessions: [TeamSession] = []
    var teamMessage: String?
    var teamRunningIDs: Set<String> = []
    @ObservationIgnored private var teamCoordinators: [String: TeamCoordinator] = [:]
    @ObservationIgnored private var teamJobs: [String: Task<Void, Never>] = [:]
    var automationError: String?
    var automationRunningID: String?
    @ObservationIgnored private var automationLoopTask: Task<Void, Never>?

    init() {
        // 数据目录:~/Library/Application Support/HiveHarness/
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let base = HiveRuntimeEnvironment.dataDirectoryOverride ?? appSupport.appendingPathComponent("HiveHarness", isDirectory: true)
        let legacyBase = appSupport.appendingPathComponent("ShizukuClaw", isDirectory: true)
        if !fm.fileExists(atPath: base.path), fm.fileExists(atPath: legacyBase.path) {
            try? fm.copyItem(at: legacyBase, to: base)
        }
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)

        configStore = ConfigStore(fileURL: base.appendingPathComponent("config.json"))
        let newKeychain = KeychainStore(service: HiveRuntimeEnvironment.keychainService)
        keychain = newKeychain
        // 工作区放在用户可见的 Documents/HiveHarness/(Application Support 深处用户找不到)
        let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        let ws = HiveRuntimeEnvironment.workspaceOverride ?? documents.appendingPathComponent("HiveHarness", isDirectory: true)
        let legacyWorkspaceRoot = documents.appendingPathComponent("ShizukuClaw", isDirectory: true)
        if !fm.fileExists(atPath: ws.path), fm.fileExists(atPath: legacyWorkspaceRoot.path) {
            try? fm.copyItem(at: legacyWorkspaceRoot, to: ws)
        }
        workspace = ws
        workspaceService = WorkspaceService(root: ws)
        try? fm.createDirectory(at: ws, withIntermediateDirectories: true)
        let accountStore = LocalAccountStore(workspace: ws)
        localAccountStore = accountStore
        let existingProfile = accountStore.loadProfile()
        localAccountProfile = existingProfile
        localAccount = existingProfile?.account

        // 插件工坊:~/Documents/HiveHarness/plugin-studio/<id>/
        let studioRoot = ws.appendingPathComponent("plugin-studio", isDirectory: true)
        pluginStudio = PluginAuthoringService(root: studioRoot)

        // 用户人格目录:~/Documents/HiveHarness/personas/<id>.json
        let personaDir = ws.appendingPathComponent("personas", isDirectory: true)
        try? FileManager.default.createDirectory(at: personaDir, withIntermediateDirectories: true)
        personasDirectory = personaDir
        personas = PersonaStore(userDirectory: personaDir)

        // MCP 配置目录:~/Documents/HiveHarness/mcp/servers.json
        let mcpDir = ws.appendingPathComponent("mcp", isDirectory: true)
        try? FileManager.default.createDirectory(at: mcpDir, withIntermediateDirectories: true)
        mcpDirectory = mcpDir
        mcpRegistry = MCPRegistry(configs: MCPConfigLoader.load(directory: mcpDir))

        // 用户技能目录:~/Documents/HiveHarness/skills/<id>/SKILL.md
        let skillsDir = ws.appendingPathComponent("skills", isDirectory: true)
        try? FileManager.default.createDirectory(at: skillsDir, withIntermediateDirectories: true)
        skillsDirectory = skillsDir
        skillStore = SkillStore(userDirectory: skillsDir)
        skillEvolver = SkillEvolver(skillsDirectory: skillsDir)

        // 不在启动时读取钥匙串,避免每次重建签名后弹系统授权框;需要时再读。
        marketplace = MarketplaceService(githubToken: "")
        marketplaceInstaller = MarketplaceInstaller(githubToken: "", skillStore: skillStore, mcpDirectory: mcpDir)

        // 迁移旧工作区文件(Application Support/workspace -> Documents/HiveHarness)
        let legacyWorkspace = base.appendingPathComponent("workspace", isDirectory: true)
        if FileManager.default.fileExists(atPath: legacyWorkspace.path) {
            if let legacyFiles = try? FileManager.default.contentsOfDirectory(atPath: legacyWorkspace.path) {
                for file in legacyFiles {
                    let src = legacyWorkspace.appendingPathComponent(file)
                    let dst = ws.appendingPathComponent(file)
                    if !FileManager.default.fileExists(atPath: dst.path) {
                        try? FileManager.default.copyItem(at: src, to: dst)
                    }
                }
            }
            try? FileManager.default.removeItem(at: legacyWorkspace)
        }

        // 必须在 configStore.load() 之前判断：load() 在缺失时会补写默认 config.json。
        let configExistedAtLaunch = fm.fileExists(atPath: base.appendingPathComponent("config.json").path)
        let loadedConfig = configStore.load()
        var normalized = loadedConfig.normalized()
        let migratedKeys = Self.migrateMisplacedAPIKeys(&normalized)
        config = normalized
        if normalized != loadedConfig || migratedKeys {
            try? configStore.save(normalized)
        }
        // 旧钥匙串迁移不再放在启动路径:读取旧服务会触发系统授权框。
        // 需要时在设置 → 模型中重新填写 API Key;新 Key 直接写入新服务。

        apiKey = ""
        selectedPersona = loadedConfig.agent.defaultPersona
        store = try! SQLiteStore(path: base.appendingPathComponent("agent.db").path)

        // 上次进程崩溃/退出时遗留的 running 运行在启动时标为 interrupted。
        _ = try? store.recoverInterruptedRuns()
        loadSessions()
        loadBackgroundTasks()
        if personas.load(id: selectedPersona) == nil {
            selectedPersona = personas.defaultPersona()?.id ?? "assistant"
        }
        skills = skillStore.all()
        skillProposals = skillEvolver.proposals()
        pluginProjects = pluginStudio.listProjects()
        refreshContextLimit()
        reloadAutomations()
        refreshCostReport()
        localAccountAutoSave = (UserDefaults.standard.object(forKey: Self.localAccountAutoSaveKey) as? Bool) ?? true
        let onboardingDone = UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey)
        // 新安装/新默认配置显示首次引导；若保留了本地账号 profile 但配置已丢(疑似重装)，也重新显示以提供恢复入口。
        showOnboarding = !onboardingDone || (!configExistedAtLaunch && existingProfile != nil)
        automationLoopTask = Task { [weak self] in
            await self?.automationLoop()
        }

        if config.gateway.enabled {
            Task { [weak self] in
                await self?.startGateway()
            }
        }
    }

    /// 修复历史配置中把 API Key 误填到模型名的数据;Key 移入 Keychain。
    @discardableResult
    private static func migrateMisplacedAPIKeys(
        _ config: inout AppConfig
    ) -> Bool {
        var changed = false
        let fallbackModel = config.llm.model
        for id in config.models.keys {
            guard var model = config.models[id] else { continue }
            let split = APIKeyDetector.splitMisplacedKey(
                modelField: model.model,
                fallbackModel: fallbackModel
            )
            guard let key = split.key else { continue }
            // 不在启动阶段写钥匙串(会触发系统授权框);Key 已从配置移除。
            _ = key
            model.model = split.model
            if model.name.isEmpty || APIKeyDetector.looksLikeAPIKey(model.name) {
                model.name = split.model
            }
            config.models[id] = model
            changed = true
        }
        if APIKeyDetector.looksLikeAPIKey(config.llm.model) {
            config.llm.model = config.models.values.first?.model ?? "gpt-4o-mini"
            changed = true
        }
        return changed
    }

    var threadID: String {
        currentThreadID.isEmpty ? "persona:\(selectedPersona)" : currentThreadID
    }

    /// 从存储恢复当前人格的对话历史、任务计划与上下文状态
    func loadHistory() {
        taskPlanConflictMessage = nil
        pendingTaskConflict = nil
        let storedHistory = (try? store.loadMessages(threadID: threadID, persona: selectedPersona)) ?? []
        // 重启后折叠 Agent 内部工具循环消息,避免把空 assistant 占位/原始 tool 结果渲染成一串「正在思考…」。
        messages = ChatReloadPresentation.visibleMessages(storedHistory)
        taskPlan = (try? store.loadTaskPlan(threadID: threadID, persona: selectedPersona)) ?? .empty
        contextState = (try? store.loadContextState(threadID: threadID, persona: selectedPersona)) ?? .empty
        usageStats = loadUsageStats()
        lastRunUsage = .zero
        runs = (try? store.listRuns(
            threadID: threadID,
            persona: selectedPersona,
            limit: 100
        )) ?? []
    }

    func loadRuns() {
        runs = (try? store.listRuns(
            threadID: threadID,
            persona: selectedPersona,
            limit: 100
        )) ?? []
    }

    func selectPersona(_ id: String) {
        approvalLeases.removeAll()
        selectedPersona = id
        loadSessions()
    }

    var conversationTurns: [ConversationTurn] {
        ConversationTurnBuilder.build(messages)
    }

    // MARK: - 会话

    /// 载入当前人格的会话列表;旧版 `persona:<id>` 历史会自动登记为“历史会话”。
    func loadSessions() {
        draftSession = nil
        var list = (try? store.listSessions(persona: selectedPersona)) ?? []
        if list.isEmpty {
            let legacyID = "persona:\(selectedPersona)"
            let legacyMessages = (try? store.loadMessages(
                threadID: legacyID,
                persona: selectedPersona
            )) ?? []
            if !legacyMessages.isEmpty {
                let record = SessionRecord(
                    id: legacyID,
                    persona: selectedPersona,
                    title: L10n.t("历史会话", "Previous chats"),
                    preview: legacyMessages.last?.content.plainText ?? ""
                )
                try? store.upsertSession(record)
                list = [record]
            }
        }
        if list.isEmpty {
            // 不在数据库里预建空会话;首次发送时由 touchSession 落库。
            let draft = SessionRecord(
                id: "s_" + UUID().uuidString.lowercased(),
                persona: selectedPersona,
                title: L10n.t("新会话", "New chat")
            )
            draftSession = draft
            list = [draft]
        }
        sessions = list
        archivedSessions = (try? store.listArchivedSessions(persona: selectedPersona)) ?? []
        if let first = list.first {
            currentThreadID = first.id
        }
        loadHistory()
    }

    func newSession() {
        approvalLeases.removeAll()
        // 已经是空白草稿时不重复创建。
        if let draft = draftSession,
           draft.persona == selectedPersona,
           currentThreadID == draft.id,
           messages.isEmpty {
            return
        }
        let record = SessionRecord(
            id: "s_" + UUID().uuidString.lowercased(),
            persona: selectedPersona,
            title: L10n.t("新会话", "New chat")
        )
        draftSession = record
        let stored = (try? store.listSessions(persona: selectedPersona)) ?? []
        sessions = [record] + stored.filter { $0.id != record.id }
        archivedSessions = (try? store.listArchivedSessions(persona: selectedPersona)) ?? archivedSessions
        currentThreadID = record.id
        messages = []
        taskPlan = .empty
        contextState = .empty
        lastToolTrace = []
        lastFileChanges = []
        pendingDraft = nil
    }

    func selectSession(_ id: String) {
        approvalLeases.removeAll()
        if let draft = draftSession, currentThreadID == draft.id, id != draft.id {
            // 离开空白草稿:直接丢弃,不写入历史。
            draftSession = nil
            sessions.removeAll { $0.id == draft.id }
        }
        guard sessions.contains(where: { $0.id == id }) else { return }
        currentThreadID = id
        lastToolTrace = []
        lastFileChanges = []
        loadHistory()
    }

    /// 重命名会话(归档会话也可重命名)。
    func renameSession(_ id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if var draft = draftSession, draft.id == id {
            draft.title = String(trimmed.prefix(80))
            draft.updatedAt = Date()
            draftSession = draft
            if let index = sessions.firstIndex(where: { $0.id == id }) {
                sessions[index] = draft
            }
            return
        }
        guard var record = (sessions + archivedSessions).first(where: { $0.id == id }) else { return }
        record.title = String(trimmed.prefix(80))
        record.updatedAt = Date()
        try? store.upsertSession(record)
        refreshSessionLists()
    }

    /// 归档会话:数据保留,移出主列表;归档当前会话时自动切到下一个。
    func archiveSession(_ id: String) {
        approvalLeases.removeAll()
        if let draft = draftSession, draft.id == id {
            draftSession = nil
            sessions.removeAll { $0.id == id }
            selectNextAfterDraftRemoval()
            return
        }
        guard sessions.contains(where: { $0.id == id }) else { return }
        try? store.setSessionArchived(threadID: id, persona: selectedPersona, archived: true)
        if id == currentThreadID {
            let remaining = (try? store.listSessions(persona: selectedPersona)) ?? []
            if let next = remaining.first {
                currentThreadID = next.id
                loadHistory()
            } else {
                newSession()
            }
        }
        refreshSessionLists()
    }

    /// 恢复归档会话并切换到它。
    func unarchiveSession(_ id: String) {
        guard archivedSessions.contains(where: { $0.id == id }) else { return }
        try? store.setSessionArchived(threadID: id, persona: selectedPersona, archived: false)
        refreshSessionLists()
        selectSession(id)
    }

    /// 删除指定会话(当前会话被删除时自动切换)。
    func deleteSession(_ id: String) {
        approvalLeases.removeAll()
        if let draft = draftSession, draft.id == id {
            draftSession = nil
            sessions.removeAll { $0.id == id }
            selectNextAfterDraftRemoval()
            return
        }
        try? store.deleteSession(threadID: id, persona: selectedPersona)
        if id == currentThreadID {
            let remaining = (try? store.listSessions(persona: selectedPersona)) ?? []
            if let next = remaining.first {
                currentThreadID = next.id
                loadHistory()
            } else {
                newSession()
            }
        }
        refreshSessionLists()
    }

    private func selectNextAfterDraftRemoval() {
        let stored = (try? store.listSessions(persona: selectedPersona)) ?? []
        if let next = stored.first {
            currentThreadID = next.id
            loadHistory()
            refreshSessionLists()
        } else {
            newSession()
        }
    }

    private func refreshSessionLists() {
        var active = (try? store.listSessions(persona: selectedPersona)) ?? []
        if let draft = draftSession {
            active.removeAll { $0.id == draft.id }
            active.insert(draft, at: 0)
        }
        sessions = active
        archivedSessions = (try? store.listArchivedSessions(persona: selectedPersona)) ?? []
        if sessions.isEmpty {
            newSession()
            return
        }
        if !sessions.contains(where: { $0.id == currentThreadID }) {
            currentThreadID = sessions[0].id
            loadHistory()
        }
    }

    /// 复制当前可见消息到独立会话(重新生成消息 id)。
    func forkCurrentSession() {
        approvalLeases.removeAll()
        let source = (try? store.listSessions(persona: selectedPersona))?
            .first { $0.id == currentThreadID }
        let sourceMessages = (try? store.loadMessages(
            threadID: currentThreadID,
            persona: selectedPersona
        )) ?? []
        guard !sourceMessages.isEmpty else {
            errorMessage = L10n.t("当前会话为空,无法分叉", "The current conversation is empty, so it cannot be forked.")
            return
        }
        let target = "s_" + UUID().uuidString.lowercased()
        let copied = sourceMessages.map { message in
            ChatMessage(
                role: message.role,
                content: message.content,
                toolCalls: message.toolCalls,
                toolCallID: message.toolCallID,
                toolName: message.toolName,
                fileAttachments: message.fileAttachments
            )
        }
        try? store.saveMessages(threadID: target, persona: selectedPersona, messages: copied)
        let record = SessionRecord(
            id: target,
            persona: selectedPersona,
            title: (source?.title ?? L10n.t("会话", "Chat")) + L10n.t(" · 分叉", " · Fork"),
            preview: source?.preview ?? ""
        )
        try? store.upsertSession(record)
        sessions = (try? store.listSessions(persona: selectedPersona)) ?? [record]
        archivedSessions = (try? store.listArchivedSessions(persona: selectedPersona)) ?? archivedSessions
        currentThreadID = target
        loadHistory()
    }

    /// 撤销最近一轮:删除该用户消息及其后的回复,把内容回填为草稿。
    func undoLastTurn() {
        let all = (try? store.loadMessages(threadID: threadID, persona: selectedPersona)) ?? []
        guard let index = all.lastIndex(where: { $0.role == .user }) else {
            errorMessage = L10n.t("没有可撤销的用户消息", "No user message to undo.")
            return
        }
        let kept = Array(all.prefix(index))
        try? store.saveMessages(threadID: threadID, persona: selectedPersona, messages: kept)
        try? store.deleteTaskPlan(threadID: threadID, persona: selectedPersona)
        try? store.deleteContextState(threadID: threadID, persona: selectedPersona)
        messages = kept
        taskPlan = .empty
        contextState = .empty
        lastToolTrace = []
        pendingDraft = all[index].content.plainText
        touchSession(userText: all[index].content.plainText, reply: "", threadID: threadID, persona: selectedPersona)
    }

    func clearCurrentSession() {
        approvalLeases.removeAll()
        try? store.saveMessages(threadID: threadID, persona: selectedPersona, messages: [])
        try? store.deleteTaskPlan(threadID: threadID, persona: selectedPersona)
        try? store.deleteContextState(threadID: threadID, persona: selectedPersona)
        messages = []
        taskPlan = .empty
        contextState = .empty
        usageStats = .zero
        lastRunUsage = .zero
        saveUsageStats()
        lastToolTrace = []
        lastFileChanges = []
    }

    func deleteCurrentSession() {
        deleteSession(currentThreadID)
    }

    /// 更新会话标题/预览与最近时间。
    private func touchSession(
        userText: String,
        reply: String,
        threadID: String,
        persona: String
    ) {
        let existing = (try? store.listSessions(persona: persona))?
            .first { $0.id == threadID }
            ?? (draftSession?.id == threadID ? draftSession : nil)
        let now = Date()
        let trimmedUser = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if let existing, existing.title != L10n.t("新会话", "New chat"), existing.title != "New chat", !existing.title.isEmpty {
            title = existing.title
        } else {
            title = trimmedUser.isEmpty ? L10n.t("新会话", "New chat") : String(trimmedUser.prefix(24))
        }
        let preview = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let record = SessionRecord(
            id: threadID,
            persona: persona,
            title: title,
            preview: preview,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        try? store.upsertSession(record)
        if draftSession?.id == threadID {
            draftSession = nil
        }
        if persona == selectedPersona {
            sessions = (try? store.listSessions(persona: persona)) ?? sessions
            archivedSessions = (try? store.listArchivedSessions(persona: persona)) ?? archivedSessions
        }
    }

    // MARK: - 工作模式与审批

    // MARK: - 预测任务面板(用户实时编辑)

    private struct PendingTaskConflict {
        let threadID: String
        let persona: String
        let transform: (inout TaskPlan) -> Void
    }

    private var pendingTaskConflict: PendingTaskConflict?

    /// 用户编辑任务面板。写入带 revision 的原子更新;用户编辑过的条目
    /// 标记为 origin=.user,agent 的 todowrite 不会覆盖或删除它们。
    private func editUserTaskPlan(_ transform: @escaping (inout TaskPlan) -> Void) {
        let thread = currentThreadID
        let persona = selectedPersona
        let expected = taskPlan.revision
        do {
            let updated = try store.updateTaskPlan(
                threadID: thread,
                persona: persona,
                expectedRevision: expected
            ) { plan in
                transform(&plan)
                plan.lastEditedBy = .user
            }
            if thread == currentThreadID, persona == selectedPersona {
                taskPlan = updated
                taskPlanConflictMessage = nil
                pendingTaskConflict = nil
                errorMessage = nil
            }
        } catch TaskPlanError.revisionConflict(let current) {
            if thread == currentThreadID, persona == selectedPersona {
                taskPlan = (try? store.loadTaskPlan(threadID: thread, persona: persona)) ?? taskPlan
                let message = L10n.t("任务面板刚被更新到 revision \(current),你的修改尚未应用。", "The task panel was just updated to revision \(current); your changes were not applied.")
                taskPlanConflictMessage = message
                pendingTaskConflict = PendingTaskConflict(
                    threadID: thread,
                    persona: persona,
                    transform: transform
                )
                errorMessage = message
            }
        } catch {
            errorMessage = L10n.t("任务面板更新失败:\(error.localizedDescription)", "Could not update the task panel: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    /// 解决用户编辑与 Agent 更新的 revision 冲突:
    /// 保留我的 → 在最新 revision 上重放本次编辑(合并);
    /// 采用最新 → 放弃本次编辑并保留最新计划。
    func resolveTaskPlanConflict(keepMine: Bool) {
        let pending = pendingTaskConflict
        pendingTaskConflict = nil
        taskPlanConflictMessage = nil
        guard keepMine, let pending else {
            errorMessage = nil
            return
        }
        guard pending.threadID == currentThreadID, pending.persona == selectedPersona else {
            errorMessage = nil
            return
        }
        let latest = (try? store.loadTaskPlan(threadID: pending.threadID, persona: pending.persona)) ?? .empty
        do {
            let updated = try store.updateTaskPlan(
                threadID: pending.threadID,
                persona: pending.persona,
                expectedRevision: latest.revision
            ) { plan in
                pending.transform(&plan)
                plan.lastEditedBy = .user
            }
            taskPlan = updated
            errorMessage = nil
        } catch TaskPlanError.revisionConflict(let current) {
            taskPlan = (try? store.loadTaskPlan(threadID: pending.threadID, persona: pending.persona)) ?? taskPlan
            let message = L10n.t("任务面板再次被更新到 revision \(current),你的修改仍未应用。", "The task panel was updated again to revision \(current); your changes are still not applied.")
            taskPlanConflictMessage = message
            pendingTaskConflict = pending
            errorMessage = message
        } catch {
            errorMessage = L10n.t("任务面板更新失败:\(error.localizedDescription)", "Could not update the task panel: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    /// 手动刷新任务面板(例如 revision 冲突后)。
    func reloadTaskPlan() {
        taskPlan = (try? store.loadTaskPlan(threadID: currentThreadID, persona: selectedPersona)) ?? .empty
        taskPlanConflictMessage = nil
        pendingTaskConflict = nil
        if errorMessage?.contains("任务面板") == true || errorMessage?.contains("Task panel") == true { errorMessage = nil }
    }

    /// 添加任务。round:1=本轮,2=下一轮,3=再下一轮。
    func addTaskPlanItem(content: String, round: Int = 1, priority: TaskPriority = .medium) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editUserTaskPlan { plan in
            let item = TaskItem(
                content: trimmed,
                status: .pending,
                priority: priority,
                round: round,
                origin: .user
            )
            plan.items.append(item)
        }
    }

    /// 用户修改任务内容。保留 id/status/round/priority,并标记为 user 来源。
    func editTaskPlanContent(_ id: UUID, content: String) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editUserTaskPlan { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            plan.items[index].content = trimmed
            plan.items[index].origin = .user
        }
    }

    /// 用户设置任务状态。只允许一个 in_progress;设置新的 in_progress 会把旧的降为 pending。
    func setTaskPlanStatus(_ id: UUID, status: TaskStatus) {
        editUserTaskPlan { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            if status == .inProgress {
                for other in plan.items.indices where plan.items[other].id != id
                    && plan.items[other].status == .inProgress {
                    plan.items[other].status = .pending
                }
            }
            plan.items[index].status = status
            plan.items[index].origin = .user
        }
    }

    /// 用户设置预测轮次。
    func setTaskPlanRound(_ id: UUID, round: Int) {
        guard (1...12).contains(round) else { return }
        editUserTaskPlan { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            plan.items[index].round = round
            plan.items[index].origin = .user
        }
    }

    /// 用户设置优先级。
    func setTaskPlanPriority(_ id: UUID, priority: TaskPriority) {
        editUserTaskPlan { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            plan.items[index].priority = priority
            plan.items[index].origin = .user
        }
    }

    /// 在同一预计轮次内上移/下移任务(用户排序)。
    func moveTaskPlanItem(_ id: UUID, direction: Int) {
        editUserTaskPlan { plan in
            _ = plan.moveItem(id, direction: direction)
        }
    }

    /// 批量完成所有待办/进行中任务。
    func completeAllTaskPlanItems() {
        editUserTaskPlan { plan in plan.completeAllActive() }
    }

    /// 批量取消所有待办/进行中任务。
    func cancelAllTaskPlanItems() {
        editUserTaskPlan { plan in plan.cancelAllActive() }
    }

    /// 用户删除任务。
    func deleteTaskPlanItem(_ id: UUID) {
        editUserTaskPlan { plan in
            plan.items.removeAll { $0.id == id }
        }
    }

    /// 应用 agent 的 planUpdated 事件:忽略比当前用户编辑更旧的 revision。
    private func applyAgentPlanUpdate(_ plan: TaskPlan) {
        guard plan.revision >= taskPlan.revision else { return }
        taskPlan = plan
    }

    /// 切换工作模式;进入完全控制前必须通过系统身份验证(Touch ID / 登录密码)。
    func setWorkMode(_ mode: WorkMode) async {
        guard mode != config.agent.workMode else { return }
        if mode == .full {
            guard await authenticate(reason: L10n.t("切换到完全控制模式,允许 Agent 写入工作区外文件并执行本机命令", "Switch to Full control mode, allowing the Agent to write files outside the workspace and run local commands")) else {
                errorMessage = L10n.t("身份验证未通过,工作模式保持不变", "Authentication failed; the work mode is unchanged")
                return
            }
        }
        config.agent.workMode = mode
        approvalLeases.removeAll()
        saveConfig()
        errorMessage = nil
    }

    private func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = L10n.t("取消", "Cancel")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // 没有可用的生物认证/密码时,不允许进入完全控制
            errorMessage = L10n.t("此设备不支持系统身份验证,无法进入完全控制模式", "This device does not support system authentication, so Full control mode is unavailable.")
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }

    /// Agent 调用:等待用户在界面上选择一次/始终/拒绝。
    func requestApproval(_ request: ApprovalRequest) async -> ApprovalDecision {
        // forcePrompt(taint guard):即使同一 subject 仍在 10 分钟租约内,也必须重新让用户确认。
        if approvalLeases.isAllowed(request: request) { return .once }
        return await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            pendingApproval = request
            approvalTimeout?.cancel()
            approvalTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled else { return }
                self?.resolveApproval(.reject)
            }
        }
    }

    /// 由审批条按钮调用。
    func resolveApproval(_ decision: ApprovalDecision) {
        approvalTimeout?.cancel()
        approvalTimeout = nil
        if decision == .always, let request = pendingApproval {
            approvalLeases.allow(key: request.key)
        }
        pendingApproval = nil
        approvalContinuation?.resume(returning: decision)
        approvalContinuation = nil
    }

    /// Agent 主动澄清:挂起工具循环,等待 UI 选择/补充。
    func requestClarification(_ request: ClarificationRequest) async -> ClarificationAnswer {
        await withCheckedContinuation { continuation in
            questionContinuation = continuation
            pendingQuestion = request
            questionTimeout?.cancel()
            questionTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(600))
                guard !Task.isCancelled else { return }
                self?.resolveQuestion(.cancelled)
            }
        }
    }

    /// 由问题卡片调用;跳过时传 .cancelled。
    func resolveQuestion(_ answer: ClarificationAnswer) {
        questionTimeout?.cancel()
        questionTimeout = nil
        pendingQuestion = nil
        questionContinuation?.resume(returning: answer)
        questionContinuation = nil
    }

    /// 发送消息并调用 Agent(无 API Key 时核心自动走本地回退)
    func send(_ text: String, attachments: [FileAttachment] = []) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty, !isBusy else { return }
        let requestPersona = selectedPersona
        let requestThread = threadID
        let prompt = Self.promptWithAttachments(trimmed, attachments: attachments)
        messages.append(
            ChatMessage(role: .user, content: .text(prompt), fileAttachments: attachments)
        )
        isBusy = true
        errorMessage = nil
        lastFileChanges = []
        defer { isBusy = false }

        let mcpTools = await loadMCPTools()
        let subagentTools = makeSubagentTools()
        let loop = AgentLoop(
            store: store,
            config: config,
            keychain: keychain,
            personas: personas,
            workspace: workspace,
            approvalHandler: { [weak self] request in
                guard let self else { return .reject }
                return await self.requestApproval(request)
            },
            clarificationHandler: { [weak self] request in
                guard let self else { return .cancelled }
                return await self.requestClarification(request)
            },
            clarificationMode: config.agent.clarificationMode,
            extraTools: mcpTools + skillTools + subagentTools + [CreatePluginTool(service: pluginStudio)],
            workspaceCheckpointStore: WorkspaceCheckpointStore(retentionLimit: config.agent.checkpointRetentionLimit),
            skillCatalog: skillCatalogText,
            artifactLedgerDirectory: ArtifactLedger.defaultDirectory
        )
        do {
            let result = try await loop.invoke(
                message: prompt,
                attachments: attachments,
                persona: requestPersona,
                threadID: requestThread
            )
            if requestThread == currentThreadID {
                messages.append(.text(.assistant, result.reply))
                lastToolTrace = result.trace
                taskPlan = (try? store.loadTaskPlan(threadID: requestThread, persona: requestPersona)) ?? .empty
                contextState = (try? store.loadContextState(threadID: requestThread, persona: requestPersona)) ?? .empty
            }
            if requestThread == currentThreadID {
                recordUsage(
                    result.usage,
                    modelCalls: result.modelCalls,
                    toolCalls: result.trace.count
                )
                lastFileChanges = result.trace.flatMap(\.changes)
                if result.trace.contains(where: { $0.tool == "create_plugin" }) {
                    reloadPluginProjects()
                    showPluginStudio = true
                }
            }
            touchSession(
                userText: trimmed,
                reply: result.reply,
                threadID: requestThread,
                persona: requestPersona
            )
            maybeEvolve(
                AgentTrajectory(
                    userMessage: trimmed,
                    reply: result.reply,
                    persona: requestPersona,
                    threadID: requestThread,
                    traces: result.trace
                ),
                loop: loop
            )
        } catch {
            errorMessage = L10n.t("调用失败: \(error.localizedDescription)", "Request failed: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    /// 流式发送:文本增量实时更新最后一条助手消息(打字机效果)
    func sendStreaming(_ text: String, attachments: [FileAttachment] = []) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty, !isBusy else { return }
        let requestPersona = selectedPersona
        let requestThread = threadID
        let prompt = Self.promptWithAttachments(trimmed, attachments: attachments)
        var streamedReply = ""

        messages.append(
            ChatMessage(role: .user, content: .text(prompt), fileAttachments: attachments)
        )
        isBusy = true
        errorMessage = nil
        lastToolTrace = []
        lastFileChanges = []
        typingPending = ""
        typingTask?.cancel()
        typingTask = nil
        defer {
            // 流结束/取消时,未决审批一律按拒绝处理,避免 Agent 永久挂起
            if pendingApproval != nil {
                resolveApproval(.reject)
            }
            if pendingQuestion != nil {
                resolveQuestion(.cancelled)
            }
            touchSession(
                userText: trimmed,
                reply: streamedReply,
                threadID: requestThread,
                persona: requestPersona
            )
            isBusy = false
        }

        // 占位助手消息,流式期间原地更新
        let placeholderID = UUID()
        messages.append(ChatMessage(role: .assistant, content: .text(""), id: placeholderID))

        let mcpTools = await loadMCPTools()
        let subagentTools = makeSubagentTools()
        let loop = AgentLoop(
            store: store,
            config: config,
            keychain: keychain,
            personas: personas,
            workspace: workspace,
            approvalHandler: { [weak self] request in
                guard let self else { return .reject }
                return await self.requestApproval(request)
            },
            clarificationHandler: { [weak self] request in
                guard let self else { return .cancelled }
                return await self.requestClarification(request)
            },
            clarificationMode: config.agent.clarificationMode,
            extraTools: mcpTools + skillTools + subagentTools + [CreatePluginTool(service: pluginStudio)],
            workspaceCheckpointStore: WorkspaceCheckpointStore(retentionLimit: config.agent.checkpointRetentionLimit),
            skillCatalog: skillCatalogText,
            artifactLedgerDirectory: ArtifactLedger.defaultDirectory
        )
        do {
            for try await event in await loop.stream(
                message: prompt,
                attachments: attachments,
                persona: requestPersona,
                threadID: requestThread
            ) {
                switch event {
                case .chunk(let delta):
                    // 增量进缓冲区,由打字动画 Task 平滑渲染
                    typingPending += delta
                    pumpTyping(placeholderID: placeholderID)
                case .toolCalled(let trace):
                    lastToolTrace.append(trace)
                    // 产出文件挂到当前助手消息,渲染为可点击附件卡片
                    if !trace.files.isEmpty,
                       let index = messages.firstIndex(where: { $0.id == placeholderID }) {
                        var message = messages[index]
                        message.fileAttachments = trace.files.map { FileAttachment(path: $0) }
                        messages[index] = message
                    }
                case .planUpdated(let plan):
                    if requestThread == currentThreadID { applyAgentPlanUpdate(plan) }
                case .contextUpdated(let context):
                    if requestThread == currentThreadID { contextState = context }
                case .fallback(let text):
                    stopTyping()
                    streamedReply = text
                    updateAssistantMessage(id: placeholderID, text: text)
                case .limitReached(let text):
                    stopTyping()
                    streamedReply = text
                    updateAssistantMessage(id: placeholderID, text: text)
                case .finished(let result):
                    stopTyping()
                    streamedReply = result.reply
                    if requestThread == currentThreadID {
                        recordUsage(
                            result.usage,
                            modelCalls: result.modelCalls,
                            toolCalls: result.trace.count
                        )
                        lastFileChanges = result.trace.flatMap(\.changes)
                        if result.trace.contains(where: { $0.tool == "create_plugin" }) {
                            reloadPluginProjects()
                            showPluginStudio = true
                        }
                    }
                    updateContextUsage(
                        result.lastUsage,
                        threadID: requestThread,
                        persona: requestPersona
                    )
                    updateAssistantMessage(id: placeholderID, text: result.reply)
                    if requestThread == currentThreadID {
                        lastToolTrace = result.trace
                        taskPlan = (try? store.loadTaskPlan(threadID: requestThread, persona: requestPersona)) ?? .empty
                        contextState = (try? store.loadContextState(threadID: requestThread, persona: requestPersona)) ?? .empty
                        runs = (try? store.listRuns(
                            threadID: requestThread,
                            persona: requestPersona,
                            limit: 100
                        )) ?? []
                    }
                    maybeEvolve(
                        AgentTrajectory(
                            userMessage: trimmed,
                            reply: result.reply,
                            persona: requestPersona,
                            threadID: requestThread,
                            traces: result.trace
                        ),
                        loop: loop
                    )
                }
            }
        } catch {
            stopTyping()
            updateAssistantMessage(id: placeholderID, text: L10n.t("⚠️ 调用失败: \(error.localizedDescription)", "⚠️ Request failed: \(L10n.coreMessage(error.localizedDescription))"))
        }
    }

    // MARK: - 打字动画

    private var typingPending = ""
    private var typingTask: Task<Void, Never>?

    /// 启动(或延续)打字渲染:每帧从缓冲区取少量字符追加到显示文本
    private func pumpTyping(placeholderID: UUID) {
        guard typingTask == nil else { return }
        typingTask = Task {
            while !typingPending.isEmpty {
                let take = min(typingPending.count, 3)  // 每帧 3 字符
                let batch = String(typingPending.prefix(take))
                typingPending.removeFirst(take)
                if let last = messages.last(where: { $0.id == placeholderID }),
                   case .text(let current) = last.content {
                    updateAssistantMessage(id: placeholderID, text: current + batch)
                }
                try? await Task.sleep(for: .milliseconds(24))
            }
            typingTask = nil
        }
    }

    /// 结束打字:取消动画,清空残留缓冲区
    private func stopTyping() {
        typingTask?.cancel()
        typingTask = nil
        typingPending = ""
    }

    private func updateAssistantMessage(id: UUID, text: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        // 只更新文本,保留 fileAttachments 等字段(否则工具卡片会被冲掉)
        var message = messages[index]
        message.content = .text(text)
        messages[index] = message
    }

    /// 持久化配置与 API Key
    func saveConfig() {
        // 网关 Token 不落 config.json:保存前迁入 Keychain;迁移失败时保留旧值避免丢 Token。
        if !GatewayTokenStore.normalized(config.gateway.token).isEmpty {
            if migrateGatewayTokenIfNeeded() {
                config.gateway.token = ""
            } else {
                gatewayError = L10n.t("网关 Token 写入 Keychain 失败;为免丢失暂时保留旧配置字段,请检查钥匙串权限。", "Failed to store the gateway token in Keychain; keeping the old config field for now to avoid losing it. Check keychain permissions.")
            }
        }
        let normalized = config.normalized()
        config = normalized
        try? configStore.save(normalized)
        if !apiKey.isEmpty {
            try? keychain.setString(apiKey, forKey: "llm.api_key")
        }
        refreshContextLimit()
        refreshCostReport()
        syncLocalAccountProfile()
    }

    // MARK: - 首次引导 / 本地账号

    /// 当前非敏感 UI 偏好快照（本地账号 profile 用）。
    func currentUIPreferences() -> [String: AnyCodable] {
        let ud = UserDefaults.standard
        var prefs: [String: AnyCodable] = [
            HiveTheme.appearanceKey: AnyCodable(ud.string(forKey: HiveTheme.appearanceKey) ?? "system"),
            HiveTheme.glassIntensityKey: AnyCodable(ud.object(forKey: HiveTheme.glassIntensityKey) as? Double ?? HiveTheme.defaultGlassIntensity),
            HiveTheme.sidebarWidthKey: AnyCodable(ud.object(forKey: HiveTheme.sidebarWidthKey) as? Double ?? HiveTheme.defaultSidebarWidth),
            HiveTheme.showUsageBarKey: AnyCodable((ud.object(forKey: HiveTheme.showUsageBarKey) as? Bool) ?? true),
            "sidebarExpanded": AnyCodable((ud.object(forKey: "sidebarExpanded") as? Bool) ?? true),
            "selectedPersona": AnyCodable(selectedPersona),
            L10n.storageKey: AnyCodable(appLanguage),
        ]
        return prefs
    }

    private func applyUIPreferences(_ prefs: [String: AnyCodable]) {
        let ud = UserDefaults.standard
        if let v = prefs[HiveTheme.appearanceKey]?.value as? String { ud.set(v, forKey: HiveTheme.appearanceKey) }
        if let v = prefs[HiveTheme.glassIntensityKey]?.value as? Double { ud.set(v, forKey: HiveTheme.glassIntensityKey) }
        if let v = prefs[HiveTheme.glassIntensityKey]?.value as? Int { ud.set(Double(v), forKey: HiveTheme.glassIntensityKey) }
        if let v = prefs[HiveTheme.sidebarWidthKey]?.value as? Double { ud.set(v, forKey: HiveTheme.sidebarWidthKey) }
        if let v = prefs[HiveTheme.sidebarWidthKey]?.value as? Int { ud.set(Double(v), forKey: HiveTheme.sidebarWidthKey) }
        if let v = prefs[HiveTheme.showUsageBarKey]?.value as? Bool { ud.set(v, forKey: HiveTheme.showUsageBarKey) }
        if let v = prefs["sidebarExpanded"]?.value as? Bool { ud.set(v, forKey: "sidebarExpanded") }
        if let v = prefs[L10n.storageKey]?.value as? String {
            appLanguage = L10n.normalized(v)
            ud.set(appLanguage, forKey: L10n.storageKey)
        }
    }

    var localAccountStoragePath: String { localAccountStore.profileURL.path }

    func setAppLanguage(_ code: String) {
        appLanguage = L10n.normalized(code)
        UserDefaults.standard.set(appLanguage, forKey: L10n.storageKey)
        localAccountNotice = nil
        syncLocalAccountProfile()
    }

    /// 注册本地账号：显示名 + 当前非敏感设置快照；文件写入工作区 `.hive/local-account/account.json`。
    @discardableResult
    func registerLocalAccount(displayName: String) -> Bool {
        do {
            let profile = try localAccountStore.register(displayName: displayName, config: config, uiPreferences: currentUIPreferences())
            localAccountProfile = profile
            localAccount = profile.account
            localAccountNotice = L10n.t("已创建本地账号「\(profile.account.displayName)」并保存设置快照（不含 API Key）。", "Created local account “\(profile.account.displayName)” and saved a settings snapshot (no API keys).")
            return true
        } catch {
            localAccountNotice = L10n.t("创建本地账号失败: \(error.localizedDescription)", "Could not create local account: \(L10n.coreMessage(error.localizedDescription))")
            return false
        }
    }

    /// 保存当前设置到本地账号（只有已创建账号且自动保存开启时）。
    func syncLocalAccountProfile() {
        guard localAccountAutoSave, localAccountProfile != nil else { return }
        do {
            if let profile = try localAccountStore.save(config: config, uiPreferences: currentUIPreferences()) {
                localAccountProfile = profile
                localAccount = profile.account
            }
        } catch {
            localAccountNotice = L10n.t("保存设置到本地账号失败: \(error.localizedDescription)", "Could not save settings to the local account: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    func saveCurrentSettingsToLocalAccount() {
        syncLocalAccountProfile()
        if localAccountProfile != nil { localAccountNotice = L10n.t("已将当前非敏感设置保存到本地账号。", "Saved current non-sensitive settings to the local account.") }
    }

    /// 从本机本地账号恢复设置快照（不恢复 API Key/Gateway Token；它们仍在 Keychain）。
    @discardableResult
    func restoreLocalAccountSettings() -> Bool {
        guard let stored = localAccountStore.loadProfile() ?? localAccountProfile else {
            localAccountNotice = L10n.t("没有找到可恢复的本地账号。", "No local account snapshot found to restore.")
            return false
        }
        config = stored.config.normalized()
        try? configStore.save(config)
        applyUIPreferences(stored.uiPreferences)
        if let persona = stored.uiPreferences["selectedPersona"]?.value as? String, personas.load(id: persona) != nil {
            selectedPersona = persona
        } else {
            selectedPersona = config.agent.defaultPersona
        }
        localAccountProfile = stored
        localAccount = stored.account
        refreshContextLimit()
        refreshCostReport()
        loadSessions()
        _ = try? localAccountStore.save(config: config, uiPreferences: currentUIPreferences())
        localAccountNotice = L10n.t("已从本地账号恢复设置（API Key 不在此文件中，仍在系统 Keychain）。", "Restored settings from the local account (API keys are not in this file; they stay in Keychain).")
        return true
    }

    @discardableResult
    func renameLocalAccount(_ name: String) -> Bool {
        do {
            guard let profile = try localAccountStore.rename(name) else {
                localAccountNotice = L10n.t("尚未创建本地账号。", "No local account has been created yet.")
                return false
            }
            localAccountProfile = profile
            localAccount = profile.account
            localAccountNotice = L10n.t("显示名已更新为「\(profile.account.displayName)」。", "Display name updated to “\(profile.account.displayName)”.")
            return true
        } catch {
            localAccountNotice = L10n.t("重命名失败: \(error.localizedDescription)", "Rename failed: \(L10n.coreMessage(error.localizedDescription))")
            return false
        }
    }

    @discardableResult
    func deleteLocalAccount() -> Bool {
        do {
            try localAccountStore.delete()
            localAccount = nil
            localAccountProfile = nil
            localAccountNotice = L10n.t("已删除本地账号文件（不影响 API Key 与工作区文件）。", "Deleted the local account file (API keys and workspace files are untouched).")
            return true
        } catch {
            localAccountNotice = L10n.t("删除本地账号失败: \(error.localizedDescription)", "Could not delete local account: \(L10n.coreMessage(error.localizedDescription))")
            return false
        }
    }

    func setLocalAccountAutoSave(_ value: Bool) {
        localAccountAutoSave = value
        UserDefaults.standard.set(value, forKey: Self.localAccountAutoSaveKey)
        if value { syncLocalAccountProfile() }
    }

    /// 完成首次引导：必须已勾选同意条款/隐私说明。
    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingCompletedKey)
        showOnboarding = false
        if localAccountProfile != nil { syncLocalAccountProfile() }
    }

    // MARK: - 模型配置

    var activeModelID: String? {
        let normalized = config.normalized()
        return normalized.modelGroups[normalized.defaultModelGroup]?.models.first
    }

    var activeModelConfig: ModelConfig? {
        guard let id = activeModelID else { return nil }
        return config.models[id]
    }

    /// 可切换的 Agent 模型:包含启用的本地 Ollama 模型(零 Key)与已配置 Key 的云模型。
    /// 选择任意模型都会设为首选,因此本地/云可在同一面板直接切换。
    var selectableModels: [ModelConfig] {
        config.models.values
            .filter { model in
                guard model.enabled, model.isAgentCapable,
                      let provider = config.providers[model.provider], provider.enabled
                else { return false }
                return provider.isOllama || !providerKey(model.provider).isEmpty
            }
            .sorted { lhs, rhs in
                let lp = config.providers[lhs.provider]?.name ?? lhs.provider
                let rp = config.providers[rhs.provider]?.name ?? rhs.provider
                if lp != rp { return lp.localizedStandardCompare(rp) == .orderedAscending }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    func selectModel(_ id: String) {
        guard let candidate = config.models[id],
              candidate.enabled, candidate.isAgentCapable,
              let provider = config.providers[candidate.provider], provider.enabled,
              provider.isOllama || !providerKey(candidate.provider).isEmpty,
              var group = config.modelGroups[config.defaultModelGroup]
        else { return }
        group.models.removeAll { $0 == id }
        group.models.insert(id, at: 0)
        config.modelGroups[group.id] = group
        saveConfig()
    }

    /// 默认模型组首个模型的可读名称(顶栏展示)。
    var activeModelName: String {
        let normalized = config.normalized()
        guard let group = normalized.modelGroups[normalized.defaultModelGroup],
              let modelID = group.models.first,
              let model = normalized.models[modelID]
        else { return config.llm.model }
        let provider = L10n.displayProviderName(normalized.providers[model.provider]?.name ?? model.provider)
        return "\(provider) / \(L10n.displayModelName(model.name))"
    }

    func providerKey(_ providerID: String) -> String {
        (try? keychain.string(forKey: ModelRegistry.apiKeyKey(providerID: providerID))) ?? ""
    }

    func setProviderKey(_ key: String, providerID: String) {
        try? keychain.setString(key, forKey: ModelRegistry.apiKeyKey(providerID: providerID))
    }

    /// 在线工具 API Key：按 provider 分槽存 Keychain（tools.jina.api_key / tools.tavily.api_key）；
    /// 不写入 config/本地账号/日志，且切换 provider 时不会把旧 provider 的 Key 发给新 provider。
    func onlineToolsKey(provider: String? = nil) -> String {
        let p = provider ?? config.tools.normalizedProvider
        return (try? keychain.string(forKey: ToolSettings.onlineKeychainKey(provider: p))) ?? ""
    }

    func setOnlineToolsKey(_ raw: String, provider: String? = nil) {
        let p = provider ?? config.tools.normalizedProvider
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let slot = ToolSettings.onlineKeychainKey(provider: p)
        if key.isEmpty {
            try? keychain.delete(forKey: slot)
        } else {
            try? keychain.setString(key, forKey: slot)
        }
    }

    // MARK: - MCP

    /// 连接启用的 MCP 服务器并返回工具适配器;单个服务器失败会被跳过。
    func loadMCPTools() async -> [any Tool] {
        (try? await mcpRegistry.makeAdapters()) ?? []
    }

    /// 重新读取 `mcp/servers.json` 并重建连接。
    func reloadMCPConfigs() async {
        let configs = MCPConfigLoader.load(directory: mcpDirectory)
        await mcpRegistry.reload(configs: configs)
    }

    // MARK: - 技能

    private var skillTools: [any Tool] {
        [
            SkillTools.ListSkillsTool(store: skillStore),
            SkillTools.RunSkillTool(store: skillStore),
        ]
    }

    /// 渐进披露:只把 id/name/description 放进 system prompt。
    private var skillCatalogText: String {
        skills
            .filter(\.enabled)
            .map { "- \($0.id): \($0.name) — \(String($0.description.prefix(80)))" }
            .joined(separator: "\n")
    }

    func reloadSkills() {
        skillStore.reload()
        skills = skillStore.all()
    }

    func setSkillEnabled(_ id: String, enabled: Bool) {
        skillStore.setEnabled(enabled, id: id)
        skills = skillStore.all()
    }

    /// 归档 30 天未用的用户技能(移到 skills/_archive)。
    func archiveStaleSkills() {
        _ = skillStore.archiveStale(days: 30)
        skills = skillStore.all()
    }

    func skillVersions(_ id: String) -> [SkillVersion] {
        skillStore.versions(id: id)
    }

    func backupSkill(_ id: String) {
        _ = skillStore.backup(id: id)
    }

    func rollbackSkill(_ id: String, version: String) {
        try? skillStore.rollback(id: id, version: version)
        reloadSkills()
    }

    func checkSkillUpdate(_ skill: Skill) async throws -> MarketplaceUpdateStatus {
        ensureMarketplaceToken()
        return try await marketplaceInstaller.checkUpdate(for: skill)
    }

    /// 依次检查所有市场安装技能;单个失败标记 unknown,不中断批量检查。
    func checkAllSkillUpdates() async -> [String: MarketplaceUpdateStatus] {
        var result: [String: MarketplaceUpdateStatus] = [:]
        for skill in skills where skill.marketplace != nil {
            do {
                result[skill.id] = try await marketplaceInstaller.checkUpdate(for: skill)
            } catch {
                result[skill.id] = .unknown
            }
        }
        return result
    }

    func updateSkill(_ skill: Skill) async throws -> [Skill] {
        ensureMarketplaceToken()
        let installed = try await marketplaceInstaller.update(skill)
        skills = skillStore.all()
        return installed
    }

    @discardableResult
    func installSkill(from url: URL) throws -> Skill {
        let skill = try skillStore.install(from: url)
        skills = skillStore.all()
        return skill
    }

    // MARK: - 技能自进化

    func reloadSkillProposals() {
        skillProposals = skillEvolver.proposals()
    }

    func approveSkillProposal(_ proposal: SkillProposal) {
        _ = try? skillEvolver.approve(proposal)
        reloadSkills()
        reloadSkillProposals()
    }

    func rejectSkillProposal(_ proposal: SkillProposal) {
        try? skillEvolver.reject(proposal)
        reloadSkillProposals()
    }

    /// 每累计 10 次工具迭代触发一次反思生成技能提案(Hermes 风格节流)。
    private func maybeEvolve(_ trajectory: AgentTrajectory, loop: AgentLoop) {
        guard config.agent.autoEvolveSkills else { return }
        toolIterationsSinceEvolution += trajectory.traces.count
        guard toolIterationsSinceEvolution >= 10 else { return }
        toolIterationsSinceEvolution = 0

        let existing = skills
        Task { [weak self] in
            guard let self else { return }
            let proposal = await self.skillEvolver.consider(
                trajectory: trajectory,
                existingSkills: existing,
                reflect: { system, user in
                    try await loop.complete(prompt: user, system: system)
                }
            )
            if let proposal {
                self.skillProposals = self.skillEvolver.proposals()
                self.errorMessage = L10n.t("已生成技能提案: \(proposal.name)(在设置 → 技能中批准)", "Generated a skill proposal: \(proposal.name) (approve it in Settings → Skills)")
            }
        }
    }

    // MARK: - 子代理 / 后台任务

    /// 从 SQLite 恢复任务台账；上次运行中的任务不会自动重试，避免未经确认的 API 消耗。
    private func loadBackgroundTasks() {
        let stored = (try? store.loadBackgroundTasks()) ?? []
        let recovered = BackgroundTaskRecovery.recover(stored)
        backgroundTasks = recovered
        if recovered != stored {
            persistBackgroundTasks()
        }
    }

    private func persistBackgroundTasks() {
        try? store.saveBackgroundTasks(backgroundTasks)
    }

    private func makeSubagentTools() -> [any Tool] {
        [
            RunSubagentTool { [weak self] request in
                guard let self else {
                    return SubagentResult(title: request.title, reply: L10n.t("主进程已退出", "The main process exited"), success: false)
                }
                return await self.performSubagent(request)
            },
            RunSubagentClusterTool { [weak self] request in
                guard let self else {
                    return SubagentResult(title: request.title, reply: L10n.t("主进程已退出", "The main process exited"), success: false)
                }
                return await self.performSubagent(request)
            },
            SpawnAgentBackgroundTaskTool { [weak self] title, prompt in
                guard let self else { return "" }
                return await self.spawnAgentBackgroundTask(title: title, prompt: prompt)
            },
        ]
    }

    /// 子代理使用独立线程和只读工作模式,不会递归创建子代理。
    private func performSubagent(_ request: SubagentRequest) async -> SubagentResult {
        let started = Date()
        var subConfig = config
        subConfig.agent.workMode = .chat
        subConfig.agent.maxRounds = min(4, max(1, config.agent.maxRounds))
        subConfig.agent.autoEvolveSkills = false
        subConfig.agent.clarificationMode = .off

        let loop = AgentLoop(
            store: store,
            config: subConfig,
            keychain: keychain,
            personas: personas,
            workspace: workspace,
            approvalHandler: nil,
            extraTools: [],
            skillCatalog: "",
            artifactLedgerDirectory: ArtifactLedger.defaultDirectory
        )
        let rolePrefix = request.role.isEmpty ? "" : L10n.t("角色: \(request.role)\n\n", "Role: \(request.role)\\n\\n")
        do {
            let result = try await loop.invoke(
                message: rolePrefix + request.prompt,
                persona: selectedPersona,
                threadID: "subagent_" + UUID().uuidString.lowercased()
            )
            return SubagentResult(
                title: request.title,
                reply: result.reply,
                success: result.success,
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
        } catch {
            return SubagentResult(
                title: request.title,
                reply: L10n.t("子代理失败: \(error.localizedDescription)", "Subagent failed: \(L10n.coreMessage(error.localizedDescription))"),
                success: false,
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
        }
    }

    @discardableResult
    func spawnAgentBackgroundTask(title: String, prompt: String) -> String {
        let task = AgentBackgroundTask(
            title: title,
            prompt: prompt,
            status: .running,
            attempts: 1,
            lastStartedAt: Date()
        )
        backgroundTasks.insert(task, at: 0)
        persistBackgroundTasks()
        startBackgroundJob(for: task)
        return task.id
    }

    private func startBackgroundJob(for task: AgentBackgroundTask) {
        backgroundJobs[task.id]?.cancel()
        backgroundJobs[task.id] = Task { [weak self] in
            guard let self else { return }
            let result = await self.performSubagent(
                SubagentRequest(title: task.title, prompt: task.prompt)
            )
            guard let index = self.backgroundTasks.firstIndex(where: { $0.id == task.id }) else {
                return
            }
            // 旧尝试的迟到结果不能覆盖重试后的新状态。
            guard self.backgroundTasks[index].attempts == task.attempts else { return }
            if Task.isCancelled {
                self.backgroundTasks[index].status = .cancelled
                self.backgroundTasks[index].finishedAt = Date()
                self.persistBackgroundTasks()
                self.backgroundJobs[task.id] = nil
                return
            }
            self.backgroundTasks[index].status = result.success ? .completed : .failed
            self.backgroundTasks[index].result = result.reply
            self.backgroundTasks[index].error = result.success ? nil : result.reply
            self.backgroundTasks[index].finishedAt = Date()
            self.persistBackgroundTasks()
            self.backgroundJobs[task.id] = nil
        }
    }

    /// 手动重试中断/失败/取消的只读子代理；不自动续跑，避免 API 费用失控。
    func retryAgentBackgroundTask(_ id: String) {
        guard let index = backgroundTasks.firstIndex(where: { $0.id == id }),
              backgroundTasks[index].status != .running,
              backgroundJobs[id] == nil
        else { return }
        backgroundTasks[index].status = .running
        backgroundTasks[index].result = nil
        backgroundTasks[index].error = nil
        backgroundTasks[index].finishedAt = nil
        backgroundTasks[index].attempts += 1
        backgroundTasks[index].lastStartedAt = Date()
        persistBackgroundTasks()
        startBackgroundJob(for: backgroundTasks[index])
    }

    /// 清理已结束任务；运行中的任务必须逐一取消。
    func clearFinishedBackgroundTasks() {
        backgroundTasks.removeAll { task in
            task.status != .running && task.status != .queued
        }
        persistBackgroundTasks()
    }

    func cancelAgentBackgroundTask(_ id: String) {
        backgroundJobs[id]?.cancel()
        backgroundJobs[id] = nil
        if let index = backgroundTasks.firstIndex(where: { $0.id == id }) {
            backgroundTasks[index].status = .cancelled
            backgroundTasks[index].finishedAt = Date()
            persistBackgroundTasks()
        }
    }

    // MARK: - 插件工坊

    func reloadPluginProjects() {
        pluginProjects = pluginStudio.listProjects()
    }

    func createPlugin(name: String, template: PluginTemplate) throws -> PluginProject {
        let project = try pluginStudio.create(name: name, template: template)
        reloadPluginProjects()
        return project
    }

    func savePluginFile(
        _ project: PluginProject,
        path: String,
        content: String
    ) throws -> PluginProject? {
        try pluginStudio.writeFile(project: project, path: path, content: content)
        let refreshed = pluginStudio.refresh(project: project)
        reloadPluginProjects()
        return refreshed
    }

    func validatePlugin(_ project: PluginProject) -> PluginValidationReport {
        pluginStudio.validate(project: project)
    }

    func installPlugin(_ project: PluginProject) throws -> [Skill] {
        let installed = try pluginStudio.install(
            project: project,
            skillStore: skillStore,
            mcpDirectory: mcpDirectory
        )
        reloadSkills()
        Task { await reloadMCPConfigs() }
        return installed
    }

    func exportPlugin(_ project: PluginProject) throws -> Data {
        try pluginStudio.exportBundle(project: project)
    }

    func exportPluginMarketplaceIndex() throws -> Data {
        try pluginStudio.exportMarketplaceIndex(projects: pluginProjects)
    }

    func importPlugin(data: Data) throws -> PluginProject {
        let project = try pluginStudio.importBundle(data: data)
        reloadPluginProjects()
        return project
    }

    func deletePlugin(_ project: PluginProject) throws {
        try pluginStudio.deleteProject(id: project.id)
        reloadPluginProjects()
    }

    /// 用模型返回的真实 usage 修正上下文圆环;失败时保留估算。
    private func updateContextUsage(
        _ usage: LLMUsage,
        threadID: String,
        persona: String
    ) {
        guard usage.promptTokens > 0, !usage.estimated else { return }
        var state = (try? store.loadContextState(threadID: threadID, persona: persona)) ?? contextState
        state.actualPromptTokens = usage.promptTokens
        state.actualCompletionTokens = usage.completionTokens
        if state.contextLimit <= 0 {
            state.contextLimit = config.llm.contextWindow
        }
        if threadID == currentThreadID, persona == selectedPersona {
            contextState = state
        }
        try? store.saveContextState(state, threadID: threadID, persona: persona)
    }

    /// 根据当前默认模型自动刷新会话上下文窗口与预算。
    func refreshContextLimit() {
        let normalized = config.normalized()
        guard let group = normalized.modelGroups[normalized.defaultModelGroup],
              let modelID = group.models.first,
              let model = normalized.models[modelID]
        else { return }
        let limit = max(1_024, model.contextWindow)
        var state = contextState
        state.contextLimit = limit
        state.budget = max(
            512,
            limit - min(model.maxOutputTokens, max(1, limit / 4))
        )
        state.usagePercent = state.estimatedTokens > 0
            ? min(999, Double(state.estimatedTokens) / Double(limit) * 100)
            : 0
        contextState = state
        try? store.saveContextState(state, threadID: threadID, persona: selectedPersona)
    }

    /// 把外部文件复制到工作区 uploads/,避免依赖原路径的访问权限。
    func importAttachments(from urls: [URL]) -> [FileAttachment] {
        let fm = FileManager.default
        let uploads = workspace.appendingPathComponent("uploads", isDirectory: true)
        try? fm.createDirectory(at: uploads, withIntermediateDirectories: true)
        var result: [FileAttachment] = []
        for url in urls.prefix(12) {
            guard url.isFileURL else { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= 30 * 1024 * 1024 else {
                errorMessage = L10n.t("附件超过 30MB,已跳过: \(url.lastPathComponent)", "Attachment exceeds 30 MB and was skipped: \(url.lastPathComponent)")
                continue
            }
            let safeName = url.lastPathComponent.replacingOccurrences(of: "/", with: "-")
            let target = uploads.appendingPathComponent(
                UUID().uuidString.lowercased().prefix(8) + "-" + safeName
            )
            do {
                try fm.copyItem(at: url, to: target)
                result.append(FileAttachment(path: target.path, name: url.lastPathComponent))
            } catch {
                errorMessage = L10n.t("复制附件失败: \(url.lastPathComponent)", "Failed to copy attachment: \(url.lastPathComponent)")
            }
        }
        return result
    }

    private static func promptWithAttachments(
        _ text: String,
        attachments: [FileAttachment]
    ) -> String {
        guard !attachments.isEmpty else { return text }
        let list = attachments.map { "- \($0.name): \($0.path)" }.joined(separator: "\n")
        let body = text.isEmpty ? L10n.t("(用户只上传了附件)", "(The user only uploaded attachments)") : text
        return "\(body)\n\n[用户上传附件]\n\(list)\n" + L10n.t("请用 read_file 读取需要的内容;图片不要用 read_file 读取。", "Use read_file to read the content you need; do not use read_file on images.")
    }

    // MARK: - AI 用量

    private var usageKVKey: String { "usage.\(threadID)" }

    private func loadUsageStats() -> UsageStats {
        guard let value = try? store.getKV(key: usageKVKey),
              let dict = value.value as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let stats = try? JSONDecoder().decode(UsageStats.self, from: data)
        else { return .zero }
        return stats
    }

    private func saveUsageStats() {
        guard let data = try? JSONEncoder().encode(usageStats),
              let object = try? JSONSerialization.jsonObject(with: data)
        else { return }
        try? store.setKV(key: usageKVKey, value: AnyCodable(object))
    }

    func recordUsage(_ usage: LLMUsage, modelCalls: Int, toolCalls: Int) {
        usageStats.record(usage, modelCalls: modelCalls, toolCalls: toolCalls)
        lastRunUsage = usage
        saveUsageStats()
        refreshCostReport()
        refreshArtifacts()
    }

    func refreshCostReport() {
        costReport = CostGovernor(configuration: config.cost).report(now: Date())
    }

    func refreshArtifacts() {
        artifactRecords = ArtifactLedger(directory: ArtifactLedger.defaultDirectory).list(limit: 200)
    }

    func pruneArtifacts() {
        let result = ArtifactLedger(directory: ArtifactLedger.defaultDirectory).prune(now: Date())
        artifactLedgerMessage = L10n.t("已清理过期产物记录 \(result.removedRecords) 条 / blob \(result.removedBlobs) 个", "Purged expired artifact records: \(result.removedRecords) / blobs: \(result.removedBlobs)")
        refreshArtifacts()
    }

    func refreshSupplyChain() {
        let service = SupplyChainService()
        let plugins = workspace.appendingPathComponent("plugin-studio", isDirectory: true)
        supplyChainReport = service.audit(skillsDirectory: skillsDirectory, pluginsDirectory: plugins)
        supplyChainQuarantine = service.quarantineRecords()
    }

    func quarantineSupplyChainItem(_ item: SupplyChainItem) {
        let service = SupplyChainService()
        do {
            let record = try service.quarantine(
                directory: URL(fileURLWithPath: item.directory),
                reason: L10n.t("用户手动隔离(供应链审计)", "Manually quarantined by the user (supply-chain audit)"),
                kind: item.kind
            )
            supplyChainMessage = L10n.t("已隔离 \(item.name) → \(record.quarantinedPath)", "Quarantined \(item.name) → \(record.quarantinedPath)")
            skillStore.reload()
            skills = skillStore.all()
            refreshSupplyChain()
        } catch {
            supplyChainMessage = L10n.t("隔离失败: \(error.localizedDescription)", "Quarantine failed: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    func restoreSupplyChainQuarantine(_ record: SupplyChainQuarantineRecord) {
        do {
            let url = try SupplyChainService().restoreQuarantine(recordID: record.id)
            supplyChainMessage = L10n.t("已恢复隔离项 → \(url.path)", "Restored quarantined item → \(url.path)")
            skillStore.reload()
            skills = skillStore.all()
            refreshSupplyChain()
        } catch {
            supplyChainMessage = L10n.t("恢复失败: \(error.localizedDescription)", "Restore failed: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    func resetUsageStats() {
        usageStats = .zero
        lastRunUsage = .zero
        saveUsageStats()
    }

    // MARK: - 插件市场

    var githubToken: String {
        (try? keychain.string(forKey: "github.token")) ?? ""
    }

    /// 惰性读取钥匙串:避免启动时弹授权;首次进入市场再装载已保存 Token。
    private func ensureMarketplaceToken() {
        guard !marketplaceTokenLoaded else { return }
        marketplaceTokenLoaded = true
        guard let token = try? keychain.string(forKey: "github.token"),
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        marketplace = MarketplaceService(githubToken: trimmed)
        marketplaceInstaller = MarketplaceInstaller(
            githubToken: trimmed,
            skillStore: skillStore,
            mcpDirectory: mcpDirectory
        )
    }

    func setGitHubToken(_ token: String) {
        try? keychain.setString(token, forKey: "github.token")
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        marketplaceTokenLoaded = true
        marketplace = MarketplaceService(githubToken: trimmed)
        marketplaceInstaller = MarketplaceInstaller(githubToken: trimmed, skillStore: skillStore, mcpDirectory: mcpDirectory)
    }

    func searchMarketplace(
        query: String,
        source: MarketplaceSource?,
        page: Int = 1
    ) async -> MarketplaceResult {
        ensureMarketplaceToken()
        return await marketplace.feed(query: query, source: source, page: page)
    }

    func importMarketplaceLink(_ raw: String) async throws -> MarketplaceItem {
        ensureMarketplaceToken()
        return try await marketplace.importLink(raw)
    }

    func expandMarketplaceItem(_ item: MarketplaceItem) async throws -> [MarketplaceItem] {
        ensureMarketplaceToken()
        return try await marketplace.expand(item: item)
    }

    func planMarketplaceInstall(_ item: MarketplaceItem) async throws -> MarketplaceInstallPlan {
        ensureMarketplaceToken()
        return try await marketplaceInstaller.plan(for: item)
    }

    @discardableResult
    func installMarketplacePlan(_ plan: MarketplaceInstallPlan) throws -> [Skill] {
        let installed = try marketplaceInstaller.install(plan)
        skills = skillStore.all()
        return installed
    }

    // MARK: - 本地网关

    var gatewayBaseURL: String {
        "http://127.0.0.1:\(gatewayPort ?? config.gateway.port)/v1"
    }

    /// 网关 Token 只从 Keychain 读取(兼容尚未迁移的旧 config 字段);不写入 config.json。
    var gatewayToken: String {
        GatewayTokenStore.load(keychain: keychain, legacyConfigToken: config.gateway.token)
    }

    /// 把旧 config 明文 Token 迁入 Keychain;失败时保留旧字段供本次使用并返回 false。
    @discardableResult
    func migrateGatewayTokenIfNeeded() -> Bool {
        let legacy = GatewayTokenStore.normalized(config.gateway.token)
        guard !legacy.isEmpty else { return true }
        if GatewayTokenStore.migrateLegacy(configToken: legacy, keychain: keychain) {
            config.gateway.token = ""
            try? configStore.save(config.normalized())
            return true
        }
        return false
    }

    /// 保存/清除 Keychain 中的网关 Token;不把 Token 写入配置文件。
    func setGatewayToken(_ token: String) {
        do {
            try GatewayTokenStore.save(token, keychain: keychain)
            config.gateway.token = ""
            try? configStore.save(config.normalized())
            gatewayError = nil
        } catch {
            gatewayError = L10n.t("网关 Token 写入 Keychain 失败: \(error.localizedDescription)", "Failed to store the gateway token in Keychain: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    func startGateway() async {
        guard !gatewayRunning else { return }
        migrateGatewayTokenIfNeeded()
        let normalized = config.normalized()
        let modelIDs = normalized.models.keys.sorted()
        let token = gatewayToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            gatewayError = L10n.t("本地网关必须设置 Bearer Token 才能启动;请在设置中填写。", "The local gateway requires a bearer token before it can start; set one in Settings.")
            gatewayRunning = false
            gatewayPort = nil
            return
        }
        let router = GatewayRouter(
            models: { modelIDs },
            token: token,
            chat: { [weak self] request in
                guard let self else {
                    return GatewayChatResult(reply: L10n.t("App 已退出", "The app has exited"), model: "unavailable")
                }
                return await self.handleGatewayChat(request)
            },
            streamChat: { [weak self] request in
                AsyncThrowingStream { continuation in
                    Task { @MainActor in
                        guard let self else {
                            continuation.finish()
                            return
                        }
                        do {
                            for try await event in self.gatewayStream(request) {
                                continuation.yield(event)
                            }
                            continuation.finish()
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    }
                }
            }
        )
        let server = LocalGateway(router: router)
        do {
            let port = try await server.start(port: UInt16(clamping: normalized.gateway.port))
            gatewayServer = server
            gatewayPort = Int(port)
            gatewayRunning = true
            gatewayError = nil
            config.gateway.enabled = true
            saveConfig()
        } catch {
            gatewayError = L10n.coreMessage(error.localizedDescription)
            gatewayRunning = false
            gatewayPort = nil
        }
    }

    func stopGateway() async {
        await gatewayServer?.stop()
        gatewayServer = nil
        gatewayRunning = false
        gatewayPort = nil
        config.gateway.enabled = false
        saveConfig()
    }

    /// 网关专用 AgentLoop:固定 chat 模式 + 只读工具白名单,不继承 MCP/技能外部工具/子代理。
    private func makeGatewayLoop() -> AgentLoop {
        var gatewayConfig = config
        gatewayConfig.agent.workMode = .chat
        return AgentLoop(
            store: store,
            config: gatewayConfig,
            keychain: keychain,
            personas: personas,
            workspace: workspace,
            approvalHandler: { _ in .reject },
            extraTools: [],
            allowedToolNames: WorkMode.gatewayReadOnlyTools,
            skillCatalog: "",
            artifactLedgerDirectory: ArtifactLedger.defaultDirectory
        )
    }

    /// 网关流式请求:逐 token 产出,结束携带用量。
    private func gatewayStream(
        _ request: GatewayChatRequest
    ) -> AsyncThrowingStream<GatewayStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                let persona = request.persona ?? self.config.gateway.defaultPersona
                // 网关永远使用独立前缀,不能通过 thread_id/user 指向主会话。
                let thread = "gateway_" + (request.threadID ?? UUID().uuidString.lowercased())
                let loop = self.makeGatewayLoop()
                do {
                    var model = self.config.llm.model
                    for try await event in await loop.stream(
                        message: request.message,
                        persona: persona,
                        threadID: thread
                    ) {
                        switch event {
                        case .chunk(let delta):
                            continuation.yield(.delta(delta))
                        case .finished(let result):
                            model = result.activeModel.isEmpty
                                ? self.config.llm.model
                                : result.activeModel
                            continuation.yield(.finished(
                                model: model,
                                reply: result.reply,
                                promptTokens: TokenEstimator.estimate(request.message),
                                completionTokens: TokenEstimator.estimate(result.reply)
                            ))
                            continuation.finish()
                            return
                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    /// 网关请求:独立会话,外部写入/执行一律拒绝审批。
    private func handleGatewayChat(_ request: GatewayChatRequest) async -> GatewayChatResult {
        let persona = request.persona ?? config.gateway.defaultPersona
        // 网关永远使用独立前缀,不能通过 thread_id/user 指向主会话。
        let thread = "gateway_" + (request.threadID ?? UUID().uuidString.lowercased())
        let loop = makeGatewayLoop()
        do {
            let result = try await loop.invoke(
                message: request.message,
                persona: persona,
                threadID: thread
            )
            let model = result.activeModel.isEmpty ? config.llm.model : result.activeModel
            return GatewayChatResult(
                reply: result.reply,
                model: model,
                promptTokens: TokenEstimator.estimate(request.message),
                completionTokens: TokenEstimator.estimate(result.reply)
            )
        } catch {
            return GatewayChatResult(
                reply: L10n.t("网关调用失败: \(error.localizedDescription)", "Gateway request failed: \(L10n.coreMessage(error.localizedDescription))"),
                model: "error"
            )
        }
    }

    /// 清空当前对话(仅内存,历史仍保留在 checkpoint 中可刷新恢复)
    func clearMessages() {
        typingTask?.cancel()
        typingTask = nil
        typingPending = ""
        messages = []
    }

    var availablePersonas: [Persona] {
        personas.listPersonas()
    }

    func personaIsBuiltin(_ id: String) -> Bool {
        personas.isBuiltin(id: id)
    }

    func personaIsCustomized(_ id: String) -> Bool {
        personas.isCustomized(id: id)
    }

    func savePersona(_ persona: Persona) {
        do {
            try personas.save(persona)
            if personas.load(id: selectedPersona) == nil {
                selectedPersona = personas.defaultPersona()?.id ?? "assistant"
            }
        } catch {
            errorMessage = L10n.coreMessage(error.localizedDescription)
        }
    }

    func deletePersona(_ id: String) {
        do {
            try personas.delete(id: id)
            if selectedPersona == id {
                selectedPersona = personas.defaultPersona()?.id ?? "assistant"
                loadHistory()
            }
        } catch {
            errorMessage = L10n.coreMessage(error.localizedDescription)
        }
    }

    func resetPersona(_ id: String) {
        do {
            try personas.resetBuiltin(id: id)
            if selectedPersona == id {
                loadHistory()
            }
        } catch {
            errorMessage = L10n.coreMessage(error.localizedDescription)
        }
    }

    // MARK: - 本地 Automations (N6b)

    func reloadAutomations() {
        let scheduler = AutomationScheduler(workspace: workspace)
        automationRuntime = scheduler.state
        do {
            automationConfiguration = try scheduler.loadConfiguration()
            automationError = nil
        } catch {
            automationConfiguration = .disabled
            automationError = L10n.coreMessage(error.localizedDescription)
        }
    }

    func automationLoop() async {
        while !Task.isCancelled {
            await automationTick()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// 供测试/立即刷新使用:检查一次当前应触发的 automations 并顺序执行。
    func automationTick(now: Date = Date()) async {
        guard config.agent.automationsEnabled else { return }
        var scheduler = AutomationScheduler(workspace: workspace)
        do {
            let triggers = try scheduler.tick(now: now, globallyEnabled: true)
            for trigger in triggers {
                await executeAutomation(trigger.automation, reason: trigger.reason, scheduler: &scheduler)
            }
            automationConfiguration = try scheduler.loadConfiguration()
            automationRuntime = scheduler.state
            automationError = nil
        } catch {
            automationError = L10n.coreMessage(error.localizedDescription)
        }
    }

    func runAutomationNow(_ automation: AutomationDefinition) async {
        var scheduler = AutomationScheduler(workspace: workspace)
        await executeAutomation(automation, reason: "manual", scheduler: &scheduler)
        automationRuntime = scheduler.state
    }

    /// 自动化以固定只读工具集运行:不能写文件/跑 shell/Git 变更;不弹审批、不递归 hooks。
    private func executeAutomation(
        _ automation: AutomationDefinition,
        reason: String,
        scheduler: inout AutomationScheduler
    ) async {
        guard automationRunningID == nil else { return }
        automationRunningID = automation.id
        defer { automationRunningID = nil }
        let started = Date()
        let persona = automation.persona ?? config.agent.defaultPersona
        let thread = "automation_\(automation.id)"
        var autoConfig = config
        autoConfig.agent.workMode = .chat
        autoConfig.agent.clarificationMode = .off
        autoConfig.agent.autoEvolveSkills = false
        autoConfig.agent.hooksEnabled = false
        let loop = AgentLoop(
            store: store,
            config: autoConfig,
            keychain: keychain,
            personas: personas,
            workspace: workspace,
            approvalHandler: { _ in .reject },
            extraTools: [],
            allowedToolNames: WorkMode.gatewayReadOnlyTools,
            skillCatalog: "",
            artifactLedgerDirectory: ArtifactLedger.defaultDirectory
        )
        let duration = { max(0, Int(Date().timeIntervalSince(started) * 1000)) }
        do {
            let result = try await loop.invoke(message: automation.prompt, persona: persona, threadID: thread)
            let run = (try? store.listRuns(persona: persona, limit: 20))?.first { $0.threadID == thread }
            let record = AutomationRunRecord(
                automationID: automation.id,
                trigger: reason,
                startedAt: started,
                durationMs: duration(),
                status: "completed",
                detail: String(result.reply.prefix(1_000)),
                runID: run?.id
            )
            scheduler.recordRun(record)
        } catch {
            let record = AutomationRunRecord(
                automationID: automation.id,
                trigger: reason,
                startedAt: started,
                durationMs: duration(),
                status: "failed",
                detail: error.localizedDescription
            )
            scheduler.recordRun(record)
        }
    }

    // MARK: - worktree 并行团队 (N12b)

    func refreshTeams() async {
        teamSessions = await TeamCoordinator().list()
    }

    private func upsertTeam(_ session: TeamSession) {
        if let index = teamSessions.firstIndex(where: { $0.id == session.id }) {
            teamSessions[index] = session
        } else {
            teamSessions.insert(session, at: 0)
        }
    }

    private func teamCoordinator(for id: String) -> TeamCoordinator {
        if let existing = teamCoordinators[id] { return existing }
        let created = TeamCoordinator()
        teamCoordinators[id] = created
        return created
    }

    /// 缓存的 Git 仓库检测结果;绝不在 SwiftUI body 中同步跑 git 子进程(会触发 AttributeGraph 重入崩溃)。
    var isTeamWorkspaceGitRepo: Bool = false

    func refreshTeamWorkspaceGitState() async {
        let ws = workspace
        let ok = await Task.detached(priority: .utility) {
            (try? GitWorkflowService(root: ws).status().isRepository) ?? false
        }.value
        isTeamWorkspaceGitRepo = ok
    }

    var teamPlanCandidates: [TaskItem] {
        taskPlan.items.filter { $0.status != .completed && $0.status != .cancelled }
    }

    var teamDefaultGoal: String {
        let text = messages.last(where: { $0.role == .user })?.content.plainText ?? ""
        return String(text.prefix(500))
    }

    /// 用当前会话预测任务面板(未完成项,最多 4 个)创建团队;每个任务独立 worktree。
    func startTeamFromPlan(goal: String, maxConcurrency: Int, budgetUSD: Double?) async {
        guard isBusy == false else {
            teamMessage = L10n.t("当前会话正在运行,请等待本轮结束再创建团队。", "The current conversation is running; wait for this turn to finish before creating a team.")
            return
        }
        await refreshTeamWorkspaceGitState()
        guard isTeamWorkspaceGitRepo else {
            teamMessage = L10n.t("当前工作区不是 Git 仓库,无法创建 worktree 团队;请先 git init/使用 Git 工作区。", "The current workspace is not a Git repository, so a worktree team cannot be created; run git init first or use a Git workspace.")
            return
        }
        let items = Array(teamPlanCandidates.prefix(4))
        guard !items.isEmpty else {
            teamMessage = L10n.t("当前预测任务面板没有未完成任务;请先在任务面板添加任务。", "The forecast task panel has no unfinished tasks; add tasks to the panel first.")
            return
        }
        let goalText = goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? teamDefaultGoal : goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGoal = goalText.isEmpty ? L10n.t("完成当前任务计划", "Complete the current task plan") : goalText
        let inputs = items.map { item in
            TeamTaskInput(
                title: item.content,
                prompt: L10n.t("团队目标: \(effectiveGoal)\n\n子任务: \(item.content)\n请只完成这个子任务,并在结束时简要总结改动与验证结果。", "Team goal: \(effectiveGoal)\\n\\nSubtask: \(item.content)\\nComplete only this subtask and finish with a brief summary of changes and validation results.")
            )
        }
        let coordinator = TeamCoordinator()
        do {
            let session = try await coordinator.prepare(
                workspace: workspace, tasks: inputs, maxConcurrency: min(4, max(2, maxConcurrency)),
                budgetUSD: budgetUSD
            )
            teamCoordinators[session.id] = coordinator
            upsertTeam(session)
            syncTeamToTaskPlan(session)
            teamMessage = L10n.t("已创建团队 \(session.id)(\(items.count) 个 worktree agent)", "Created team \(session.id) (\(items.count) worktree agents)")
            startTeamRun(teamID: session.id)
        } catch {
            teamMessage = L10n.t("创建团队失败: \(error.localizedDescription)", "Failed to create a team: \(L10n.coreMessage(error.localizedDescription))")
        }
    }

    private func startTeamRun(teamID: String) {
        guard teamJobs[teamID] == nil else { return }
        let coordinator = teamCoordinator(for: teamID)
        let executor = TeamCoordinator.makeProductionExecutor()
        teamRunningIDs.insert(teamID)
        teamJobs[teamID] = Task { [weak self] in
            guard let self else { return }
            let runTask = Task { await coordinator.run(teamID: teamID, executor: executor) }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if let snap = await coordinator.session(teamID: teamID) {
                    self.upsertTeam(snap)
                    self.syncTeamToTaskPlan(snap)
                    if [.completed, .failed, .cancelled, .budgetExhausted].contains(snap.status) { break }
                }
                if runTask.isCancelled { break }
            }
            let final = await runTask.value
            self.upsertTeam(final)
            self.syncTeamToTaskPlan(final)
            self.teamRunningIDs.remove(teamID)
            self.teamJobs[teamID] = nil
            self.teamMessage = L10n.t("团队 \(teamID) 结束: \(final.status.rawValue) · \(final.completedCount)/\(final.tasks.count) 完成", "Team \(teamID) ended: \(final.status.rawValue) · \(final.completedCount)/\(final.tasks.count) done")
            await self.refreshTeams()
        }
    }

    func pauseTeam(_ id: String) async {
        let coordinator = teamCoordinator(for: id)
        await coordinator.pause(teamID: id)
        if let snap = await coordinator.session(teamID: id) { upsertTeam(snap) }
        teamMessage = L10n.t("团队 \(id) 已暂停(运行中的任务会完成;不启动新任务)", "Team \(id) paused (running tasks finish; no new tasks start)")
    }

    func resumeTeam(_ id: String) async {
        let coordinator = teamCoordinator(for: id)
        await coordinator.resume(teamID: id)
        if let snap = await coordinator.session(teamID: id) { upsertTeam(snap) }
        teamMessage = L10n.t("团队 \(id) 已恢复", "Team \(id) resumed")
    }

    func cancelTeam(_ id: String) async {
        let coordinator = teamCoordinator(for: id)
        await coordinator.cancel(teamID: id)
        if let snap = await coordinator.session(teamID: id) { upsertTeam(snap) }
        teamMessage = L10n.t("已取消团队 \(id) 的排队任务", "Cancelled queued tasks for team \(id)")
    }

    func teamReviews(for session: TeamSession) -> [TeamMergeReview] {
        TeamMergeService(workspace: URL(fileURLWithPath: session.workspace)).review(team: session)
    }

    func mergeTeamTask(teamID: String, taskID: String, strategy: TeamMergeStrategy) async {
        var found = teamSessions.first(where: { $0.id == teamID })
        if found == nil { found = await TeamCoordinator().session(teamID: teamID) }
        guard let session = found else {
            teamMessage = L10n.t("找不到团队会话 \(teamID)", "Team session \(teamID) not found")
            return
        }
        let result = TeamMergeService(workspace: URL(fileURLWithPath: session.workspace))
            .merge(team: session, taskID: taskID, strategy: strategy)
        var message = L10n.t("合并 \(result.status): \(result.message)", "Merge \(result.status): \(result.message)")
        if !result.conflictFiles.isEmpty { message += L10n.t(" · 冲突: \(result.conflictFiles.joined(separator: ", "))", " · Conflicts: \(result.conflictFiles.joined(separator: ", "))") }
        teamMessage = message
        await refreshTeams()
    }

    private func syncTeamToTaskPlan(_ session: TeamSession) {
        let sessionPath = URL(fileURLWithPath: session.workspace).resolvingSymlinksInPath().standardizedFileURL.path
        let workspacePath = workspace.resolvingSymlinksInPath().standardizedFileURL.path
        guard sessionPath == workspacePath else { return }
        let thread = currentThreadID
        let persona = selectedPersona
        guard let loaded = try? store.loadTaskPlan(threadID: thread, persona: persona) else { return }
        var probe = loaded
        guard TeamTaskPlanSync.apply(session, to: &probe) else { return }
        if let updated = try? store.updateTaskPlan(threadID: thread, persona: persona, expectedRevision: nil, transform: { plan in
            _ = TeamTaskPlanSync.apply(session, to: &plan)
        }) {
            if thread == currentThreadID, persona == selectedPersona { taskPlan = updated }
        }
    }

    // MARK: - 记忆管理

    var memories: [MemoryItem] = []
    /// 自动捕获、尚未复核的记忆;不会进入模型上下文。
    var pendingMemories: [MemoryItem] = []
    /// 已归档记忆:不参与检索/上下文,可在设置中恢复。
    var archivedMemories: [MemoryItem] = []

    func loadMemories() {
        memories = (try? store.listMemories(
            persona: selectedPersona, kind: "long_term", status: .active, limit: 200
        )) ?? []
        pendingMemories = (try? store.listMemories(
            persona: selectedPersona, kind: "long_term", status: .pending, limit: 100
        )) ?? []
        archivedMemories = (try? store.listMemories(
            persona: selectedPersona, kind: "long_term", status: .archived, limit: 200
        )) ?? []
    }

    /// 无损归档:不再参与检索/上下文,可从已归档恢复。
    func archiveMemory(_ memory: MemoryItem) {
        _ = try? store.archiveMemory(id: memory.id)
        loadMemories()
    }

    func restoreMemory(_ memory: MemoryItem) {
        _ = try? store.restoreMemory(id: memory.id)
        loadMemories()
    }

    /// 采纳待复核记忆:进入 active,之后才参与检索注入。
    func approveMemory(_ memory: MemoryItem) {
        _ = try? store.approveMemory(id: memory.id)
        loadMemories()
    }

    /// 忽略待复核记忆(从收件箱删除,不进入上下文)。
    func rejectMemory(_ memory: MemoryItem) {
        _ = try? store.deleteMemory(id: memory.id)
        loadMemories()
    }

    func updateMemory(_ memory: MemoryItem, content: String, confidence: Double) {
        _ = try? store.updateMemory(id: memory.id, content: content, confidence: confidence)
        loadMemories()
    }

    func addMemory(_ content: String) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? store.addMemory(persona: selectedPersona, content: trimmed, kind: "long_term", sourceKind: "manual", confidence: 1.0)
        loadMemories()
    }

    func deleteMemory(_ memory: MemoryItem) {
        try? store.deleteMemory(id: memory.id)
        loadMemories()
    }
}
