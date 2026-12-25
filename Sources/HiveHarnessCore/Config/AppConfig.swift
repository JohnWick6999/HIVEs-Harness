import Foundation

/// 推理等级:仅对支持 reasoning_effort 的模型发送。
public enum ReasoningEffort: String, Codable, Sendable, CaseIterable, Identifiable {
    case off
    case low
    case medium
    case high
    case max

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "关闭"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .max: return "极高"
        }
    }

    /// OpenAI 兼容接口的 reasoning_effort。
    public var apiValue: String? {
        switch self {
        case .off: return nil
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        case .max: return "high"
        }
    }

    /// DeepSeek 支持 low/high/max;medium 会被服务端映射为 high。
    public var deepSeekValue: String? {
        switch self {
        case .off: return nil
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        case .max: return "max"
        }
    }

    public var index: Int {
        Self.allCases.firstIndex(of: self) ?? 2
    }
}

/// 应用配置,字段对齐原版 `config/settings.yaml`。
/// 敏感字段(API Key)不在此结构内,统一走 `KeychainStore`。
/// N10: 成本预算/价格表设置(默认不启用预算保护;启用后由 AgentLoop 记账并暂停超限运行)。
public struct CostSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    /// 周期预算 USD;0 表示不设上限(仍可记账)。
    public var budgetUSD: Double
    /// daily / monthly / total
    public var period: String
    /// 按模型 id 子串覆盖内置示例价格;key 小写化后匹配。
    public var prices: [String: ModelPrice]
    /// 预算达到时的动作:pause(默认,暂停) | switch(自动切换到 fallbackModelID 继续)
    public var onBudgetExceeded: String
    /// switch 模式使用的降级模型(模型 id 或 model 名;需在默认 Agent 模型组或配置中存在)
    public var fallbackModelID: String?

    public init(
        enabled: Bool = false,
        budgetUSD: Double = 0,
        period: String = "daily",
        prices: [String: ModelPrice] = [:],
        onBudgetExceeded: String = "pause",
        fallbackModelID: String? = nil
    ) {
        self.enabled = enabled
        self.budgetUSD = budgetUSD
        self.period = period
        self.prices = prices
        self.onBudgetExceeded = onBudgetExceeded
        self.fallbackModelID = fallbackModelID
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case budgetUSD = "budget_usd"
        case period, prices
        case onBudgetExceeded = "on_budget_exceeded"
        case fallbackModelID = "fallback_model_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        budgetUSD = try c.decodeIfPresent(Double.self, forKey: .budgetUSD) ?? 0
        period = try c.decodeIfPresent(String.self, forKey: .period) ?? "daily"
        prices = try c.decodeIfPresent([String: ModelPrice].self, forKey: .prices) ?? [:]
        onBudgetExceeded = try c.decodeIfPresent(String.self, forKey: .onBudgetExceeded) ?? "pause"
        fallbackModelID = try c.decodeIfPresent(String.self, forKey: .fallbackModelID)
    }
}

public struct AppConfig: Codable, Sendable, Equatable {
    public struct LLM: Codable, Sendable, Equatable {
        /// 供应商标识:openai_compatible / ollama / openai
        public var provider: String
        /// 模型名,如 gpt-4o-mini / qwen2.5 / deepseek-chat
        public var model: String
        /// OpenAI 兼容端点,如 https://api.openai.com/v1 或本地中转
        public var baseURL: String
        /// 采样温度
        public var temperature: Double
        /// 模型上下文窗口(token);未知时按 32768 估算
        public var contextWindow: Int
        /// 预留的最大输出 token
        public var maxOutputTokens: Int

        public init(
            provider: String = "openai_compatible",
            model: String = "gpt-4o-mini",
            baseURL: String = "https://api.openai.com/v1",
            temperature: Double = 0.4,
            contextWindow: Int = 32_768,
            maxOutputTokens: Int = 4_096
        ) {
            self.provider = provider
            self.model = model
            self.baseURL = baseURL
            self.temperature = temperature
            self.contextWindow = contextWindow
            self.maxOutputTokens = maxOutputTokens
        }

        private enum CodingKeys: String, CodingKey {
            case provider, model, baseURL, temperature, contextWindow, maxOutputTokens
        }

        /// 兼容旧配置文件:新增字段缺失时使用默认值,避免整份配置解码失败。
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            provider = try container.decodeIfPresent(String.self, forKey: .provider) ?? "openai_compatible"
            model = try container.decodeIfPresent(String.self, forKey: .model) ?? "gpt-4o-mini"
            baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://api.openai.com/v1"
            temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.4
            contextWindow = try container.decodeIfPresent(Int.self, forKey: .contextWindow) ?? 32_768
            maxOutputTokens = try container.decodeIfPresent(Int.self, forKey: .maxOutputTokens) ?? 4_096
        }
    }

    public struct Agent: Codable, Sendable, Equatable {
        /// 工具调用最大轮数(原版 MAX_TOOL_ROUNDS = 6)
        public var maxRounds: Int
        /// 系统提示词模板
        public var systemPrompt: String
        /// 默认人格 id
        public var defaultPersona: String
        /// 工作模式(chat / sandbox / full)
        public var workMode: WorkMode
        /// 成功任务后是否自动提炼技能提案(需人工批准后启用)
        public var autoEvolveSkills: Bool
        /// 主动提问偏好(关闭 / 平衡 / 积极)
        public var clarificationMode: ClarificationMode
        /// 推理等级
        public var reasoningEffort: ReasoningEffort
        /// 是否自动加载工作区项目规则(HIVE.md/AGENTS.md/CLAUDE.md/.hive/rules)。
        public var projectRulesEnabled: Bool
        /// 文件级 Checkpoint 保留轮数(默认 100;超出后清理旧 manifest 与无引用 blob)。
        public var checkpointRetentionLimit: Int
        /// 是否启用工作区 Hooks(N6;默认关闭,需用户显式开启;需同时存在 .hive/hooks.json enabled=true)
        public var hooksEnabled: Bool
        /// 是否启用本地 Automations(N6b;默认关闭;需同时存在 .hive/automations.json enabled=true)
        public var automationsEnabled: Bool
        /// 工具写入/修改 Swift 文件后自动运行 SourceKit-LSP 诊断并回填(默认开启)
        public var autoDiagnosticsEnabled: Bool
        /// 是否启用受控浏览器(N8a;默认关闭;需同时 .hive/browser.json enabled=true + allowed_domains)
        public var browserEnabled: Bool

        public init(
            maxRounds: Int = 12,
            systemPrompt: String = "你是一个智能助手,请根据用户意图选择工具或直接回答。",
            defaultPersona: String = "assistant",
            workMode: WorkMode = .sandbox,
            autoEvolveSkills: Bool = true,
            clarificationMode: ClarificationMode = .balanced,
            reasoningEffort: ReasoningEffort = .medium,
            projectRulesEnabled: Bool = true,
            checkpointRetentionLimit: Int = 100,
            hooksEnabled: Bool = false,
            automationsEnabled: Bool = false,
            autoDiagnosticsEnabled: Bool = true,
            browserEnabled: Bool = false
        ) {
            self.maxRounds = maxRounds
            self.systemPrompt = systemPrompt
            self.defaultPersona = defaultPersona
            self.workMode = workMode
            self.autoEvolveSkills = autoEvolveSkills
            self.clarificationMode = clarificationMode
            self.reasoningEffort = reasoningEffort
            self.projectRulesEnabled = projectRulesEnabled
            self.checkpointRetentionLimit = checkpointRetentionLimit
            self.hooksEnabled = hooksEnabled
            self.automationsEnabled = automationsEnabled
            self.autoDiagnosticsEnabled = autoDiagnosticsEnabled
            self.browserEnabled = browserEnabled
        }

        private enum CodingKeys: String, CodingKey {
            case maxRounds, systemPrompt, defaultPersona, workMode, autoEvolveSkills, clarificationMode, reasoningEffort
            case projectRulesEnabled, checkpointRetentionLimit, hooksEnabled, automationsEnabled, autoDiagnosticsEnabled, browserEnabled
        }

        /// 兼容旧配置文件:workMode 缺失时按安全模式处理。
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // 旧默认 6 对多工具任务偏小;缺失时使用 12。
            maxRounds = try container.decodeIfPresent(Int.self, forKey: .maxRounds) ?? 12
            systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt)
                ?? "你是一个智能助手,请根据用户意图选择工具或直接回答。"
            defaultPersona = try container.decodeIfPresent(String.self, forKey: .defaultPersona) ?? "assistant"
            workMode = try container.decodeIfPresent(WorkMode.self, forKey: .workMode) ?? .sandbox
            autoEvolveSkills = try container.decodeIfPresent(Bool.self, forKey: .autoEvolveSkills) ?? true
            clarificationMode = try container.decodeIfPresent(ClarificationMode.self, forKey: .clarificationMode) ?? .balanced
            reasoningEffort = try container.decodeIfPresent(ReasoningEffort.self, forKey: .reasoningEffort) ?? .medium
            projectRulesEnabled = try container.decodeIfPresent(Bool.self, forKey: .projectRulesEnabled) ?? true
            checkpointRetentionLimit = try container.decodeIfPresent(Int.self, forKey: .checkpointRetentionLimit) ?? 100
            hooksEnabled = try container.decodeIfPresent(Bool.self, forKey: .hooksEnabled) ?? false
            automationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .automationsEnabled) ?? false
            autoDiagnosticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoDiagnosticsEnabled) ?? true
            browserEnabled = try container.decodeIfPresent(Bool.self, forKey: .browserEnabled) ?? false
        }
    }

    public struct Gateway: Codable, Sendable, Equatable {
        /// 是否随 App 启动
        public var enabled: Bool
        /// 监听端口(仅 127.0.0.1)
        public var port: Int
        /// 旧版本明文 Token 字段(仅迁移来源);运行时存 Keychain,保存配置/启动网关后会清空。
        public var token: String
        /// 未指定 persona 时使用
        public var defaultPersona: String

        public init(
            enabled: Bool = false,
            port: Int = 8_788,
            token: String = "",
            defaultPersona: String = "assistant"
        ) {
            self.enabled = enabled
            self.port = port
            self.token = token
            self.defaultPersona = defaultPersona
        }
    }

    public var llm: LLM
    public var agent: Agent
    /// 多提供商 / 多模型 / 回退组(旧配置为空时由 normalized() 自动迁移)
    public var providers: [String: ProviderConfig]
    public var models: [String: ModelConfig]
    public var modelGroups: [String: ModelGroup]
    public var defaultModelGroup: String
    /// 本地 OpenAI 兼容网关
    public var gateway: Gateway
    /// N10: 成本预算/账本设置
    public var cost: CostSettings
    /// 工具开关 / 可选在线增强（Beta 新增）
    public var tools: ToolSettings

    public static let `default` = AppConfig()

    public init(
        llm: LLM = .init(),
        agent: Agent = .init(),
        providers: [String: ProviderConfig] = [:],
        models: [String: ModelConfig] = [:],
        modelGroups: [String: ModelGroup] = [:],
        defaultModelGroup: String = "default",
        gateway: Gateway = .init(),
        cost: CostSettings = .init(),
        tools: ToolSettings = .init()
    ) {
        self.llm = llm
        self.agent = agent
        self.providers = providers
        self.models = models
        self.modelGroups = modelGroups
        self.defaultModelGroup = defaultModelGroup
        self.gateway = gateway
        self.cost = cost
        self.tools = tools
    }

    private enum CodingKeys: String, CodingKey {
        case llm, agent, providers, models, modelGroups, defaultModelGroup, gateway, cost, tools
    }

    /// 兼容旧配置:新增字段缺失时使用默认值,避免整份配置解码失败。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        llm = try container.decodeIfPresent(LLM.self, forKey: .llm) ?? LLM()
        agent = try container.decodeIfPresent(Agent.self, forKey: .agent) ?? Agent()
        providers = try container.decodeIfPresent([String: ProviderConfig].self, forKey: .providers) ?? [:]
        models = try container.decodeIfPresent([String: ModelConfig].self, forKey: .models) ?? [:]
        modelGroups = try container.decodeIfPresent([String: ModelGroup].self, forKey: .modelGroups) ?? [:]
        defaultModelGroup = try container.decodeIfPresent(String.self, forKey: .defaultModelGroup) ?? "default"
        gateway = try container.decodeIfPresent(Gateway.self, forKey: .gateway) ?? Gateway()
        cost = try container.decodeIfPresent(CostSettings.self, forKey: .cost) ?? CostSettings()
        tools = try container.decodeIfPresent(ToolSettings.self, forKey: .tools) ?? ToolSettings()
    }

    /// 把旧版单模型配置迁移成 provider/model/group,并补齐缺失的默认值。
    public func normalized() -> AppConfig {
        var copy = self
        // 一次性迁移旧默认 6,避免已有配置长期停在低轮数。
        if copy.agent.maxRounds == 6 {
            copy.agent.maxRounds = 12
        }
        for modelID in copy.models.keys {
            guard var model = copy.models[modelID] else { continue }
            if model.autoContextWindow,
               let detected = ModelContextResolver.contextWindow(for: model.model) {
                model.contextWindow = detected
            }
            copy.models[modelID] = model
        }
        if let group = copy.modelGroups[copy.defaultModelGroup],
           let modelID = group.models.first,
           let model = copy.models[modelID] {
            copy.llm.contextWindow = model.contextWindow
        }
        if copy.providers.isEmpty {
            copy.providers = [
                "default": ProviderConfig(
                    id: "default",
                    name: "默认提供商",
                    type: copy.llm.provider,
                    baseURL: copy.llm.baseURL,
                    enabled: true
                )
            ]
        }
        if copy.models.isEmpty {
            let providerID = copy.providers.keys.sorted().first ?? "default"
            copy.models = [
                "primary": ModelConfig(
                    id: "primary",
                    provider: providerID,
                    model: copy.llm.model,
                    name: copy.llm.model,
                    capabilities: ["chat", "tools"],
                    enabled: true,
                    contextWindow: copy.llm.contextWindow,
                    maxOutputTokens: copy.llm.maxOutputTokens,
                    temperature: copy.llm.temperature
                )
            ]
        }
        if copy.modelGroups.isEmpty {
            let modelID = copy.models.keys.sorted().first ?? "primary"
            copy.modelGroups = [
                "default": ModelGroup(
                    id: "default",
                    name: "默认模型组",
                    purpose: "agent",
                    models: [modelID]
                )
            ]
        }
        if copy.modelGroups[copy.defaultModelGroup] == nil {
            copy.defaultModelGroup = copy.modelGroups.keys.sorted().first ?? "default"
        }
        if let group = copy.modelGroups[copy.defaultModelGroup], group.models.isEmpty {
            let modelID = copy.models.keys.sorted().first ?? "primary"
            copy.modelGroups[copy.defaultModelGroup]?.models = [modelID]
        }
        return copy
    }
}

/// 配置文件读写(JSON,原生 Codable,不引第三方 YAML 依赖)。
public struct ConfigStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// 读取配置;文件不存在或损坏时回退默认值(与原版静默回退行为一致)。
    /// 旧配置的 provider/model 迁移由调用方 `normalized()` 或 ModelRegistry 完成。
    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data)
        else {
            return .default
        }
        return config
    }

    public func save(_ config: AppConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: .atomic)
    }
}
