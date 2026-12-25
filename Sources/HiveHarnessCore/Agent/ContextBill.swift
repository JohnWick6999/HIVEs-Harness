import Foundation

/// 一条模型可见上下文的来源与近似 token 成本。
public struct ContextBillSection: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var symbol: String
    public var tokens: Int
    public var count: Int
    public var detail: String

    public init(
        id: String,
        title: String,
        symbol: String,
        tokens: Int,
        count: Int = 0,
        detail: String = ""
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.tokens = tokens
        self.count = count
        self.detail = detail
    }
}

/// 一条实际注入到本轮请求的长期记忆来源收据。
public struct MemoryReceipt: Codable, Sendable, Equatable, Identifiable {
    public var memoryID: Int64
    public var contentPreview: String
    public var confidence: Double
    public var score: Double?
    public var sourceKind: String
    public var sourceThread: String?

    public var id: Int64 { memoryID }

    public init(
        memoryID: Int64,
        contentPreview: String,
        confidence: Double,
        score: Double? = nil,
        sourceKind: String = "manual",
        sourceThread: String? = nil
    ) {
        self.memoryID = memoryID
        self.contentPreview = contentPreview
        self.confidence = confidence
        self.score = score
        self.sourceKind = sourceKind
        self.sourceThread = sourceThread
    }

    public init(memory: MemoryItem) {
        self.init(
            memoryID: memory.id,
            contentPreview: String(memory.content.prefix(160)),
            confidence: memory.confidence,
            score: memory.score,
            sourceKind: memory.sourceKind,
            sourceThread: memory.sourceThread
        )
    }
}

/// 最近一次请求的 Context Bill:模型实际可见的各来源与 token 估算。
/// 不是计费账单;用于回答“这个模型为什么会知道/看到这些内容”。
public struct ContextBill: Codable, Sendable, Equatable {
    public var model: String
    public var totalTokens: Int
    public var contextLimit: Int
    public var budget: Int
    public var compacted: Bool
    public var coveredCount: Int
    public var messageCount: Int
    public var sections: [ContextBillSection]
    /// 本轮实际注入的长期记忆收据;旧账单可为 nil。
    public var memoryReceipts: [MemoryReceipt]?

    public init(
        model: String,
        totalTokens: Int,
        contextLimit: Int,
        budget: Int,
        compacted: Bool,
        coveredCount: Int,
        messageCount: Int,
        sections: [ContextBillSection],
        memoryReceipts: [MemoryReceipt]? = nil
    ) {
        self.model = model
        self.totalTokens = totalTokens
        self.contextLimit = contextLimit
        self.budget = budget
        self.compacted = compacted
        self.coveredCount = coveredCount
        self.messageCount = messageCount
        self.sections = sections
        self.memoryReceipts = memoryReceipts
    }

    /// 由模型可见请求视图生成账单。system 文本中的动态区块按 DSH/HIVE 标记切分。
    static func make(
        view: [ChatMessage],
        tools: [ToolSpec],
        model: String,
        totalTokens: Int,
        contextLimit: Int,
        budget: Int,
        compacted: Bool,
        coveredCount: Int,
        memoryReceipts: [MemoryReceipt] = []
    ) -> ContextBill {
        let systemMessages = view.filter { $0.role == .system }
        let systemText = systemMessages.map(\.content.plainText).joined(separator: "\n")
        let rules = section("[项目规则]", in: systemText)
        let repoMap = section("[仓库地图]", in: systemText)
        let memory = section("[长期记忆]", in: systemText)
        let skills = section("[技能索引]", in: systemText)
        let plan = section("[当前会话任务进度]", in: systemText)
        let summaryTexts = systemMessages
            .map(\.content.plainText)
            .filter { $0.hasPrefix("[会话压缩摘要") }
        let summaryText = summaryTexts.joined(separator: "\n")
        let dynamicTokens = [rules, repoMap, memory, skills, plan, summaryText]
            .compactMap { $0 }
            .reduce(0) { $0 + TokenEstimator.estimate($1) }
        let systemTokens = max(0, TokenEstimator.estimate(systemText) - dynamicTokens)

        let body = view.filter { $0.role != .system }
        let toolMessages = body.filter { $0.role == .tool }
        let nonToolMessages = body.filter { $0.role != .tool }
        let toolSpecTokens = TokenEstimator.estimate(tools: tools)
        let total = totalTokens

        func countLines(_ text: String) -> Int {
            text.split(separator: "\n").filter {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                return trimmed.hasPrefix("- ") && !trimmed.contains("暂无")
            }.count
        }
        func preview(_ text: String, limit: Int = 110) -> String {
            let single = text.replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return single.count > limit ? String(single.prefix(limit)) + "…" : single
        }

        var sections: [ContextBillSection] = []
        sections.append(ContextBillSection(
            id: "system",
            title: "系统提示",
            symbol: "text.badge.star",
            tokens: systemTokens,
            detail: "人格、工作模式与工具规则"
        ))
        if let rules {
            let ruleCount = rules.split(separator: "\n").filter { $0.hasPrefix("### 规则") }.count
            sections.append(ContextBillSection(
                id: "rules",
                title: "项目规则",
                symbol: "doc.text",
                tokens: TokenEstimator.estimate(rules),
                count: ruleCount,
                detail: preview(rules)
            ))
        }
        if let repoMap {
            var repoFileCount = 0
            if let firstLine = repoMap.split(separator: "\n").first(where: { $0.contains("文件 ") }) {
                let text = String(firstLine)
                if let range = text.range(of: "文件 ") {
                    let digits = text[range.upperBound...].prefix { $0.isNumber }
                    repoFileCount = Int(digits) ?? 0
                }
            }
            sections.append(ContextBillSection(
                id: "repoMap",
                title: "仓库地图",
                symbol: "map",
                tokens: TokenEstimator.estimate(repoMap),
                count: repoFileCount,
                detail: preview(repoMap)
            ))
        }
        if let memory {
            sections.append(ContextBillSection(
                id: "memory",
                title: "长期记忆",
                symbol: "brain.head.profile",
                tokens: TokenEstimator.estimate(memory),
                count: countLines(memory),
                detail: preview(memory)
            ))
        }
        if let skills, countLines(skills) > 0 {
            sections.append(ContextBillSection(
                id: "skills",
                title: "技能索引",
                symbol: "puzzlepiece.extension",
                tokens: TokenEstimator.estimate(skills),
                count: countLines(skills),
                detail: preview(skills)
            ))
        }
        if let plan, countLines(plan) > 0 {
            sections.append(ContextBillSection(
                id: "plan",
                title: "预测任务面板",
                symbol: "calendar.badge.clock",
                tokens: TokenEstimator.estimate(plan),
                count: countLines(plan),
                detail: preview(plan)
            ))
        }
        if !summaryText.isEmpty {
            sections.append(ContextBillSection(
                id: "summary",
                title: "压缩摘要",
                symbol: "arrow.down.right.and.arrow.up.left",
                tokens: TokenEstimator.estimate(summaryText),
                count: coveredCount,
                detail: preview(summaryText)
            ))
        }
        sections.append(ContextBillSection(
            id: "history",
            title: "对话历史",
            symbol: "bubble.left.and.bubble.right",
            tokens: TokenEstimator.estimate(messages: nonToolMessages),
            count: nonToolMessages.count,
            detail: "最近消息与可见任务状态"
        ))
        if !toolMessages.isEmpty {
            let toolNames = toolMessages.compactMap(\.toolName).filter { !$0.isEmpty }
            sections.append(ContextBillSection(
                id: "toolResults",
                title: "工具结果",
                symbol: "wrench.and.screwdriver",
                tokens: TokenEstimator.estimate(messages: toolMessages),
                count: toolMessages.count,
                detail: toolNames.isEmpty ? "工具返回" : Array(Set(toolNames)).sorted().joined(separator: ", ")
            ))
        }
        if toolSpecTokens > 0 {
            sections.append(ContextBillSection(
                id: "toolSpecs",
                title: "工具定义",
                symbol: "shippingbox",
                tokens: toolSpecTokens,
                count: tools.count,
                detail: tools.map(\.name).joined(separator: ", ")
            ))
        }

        // 让各分项之和与 estimatedTokens 对齐(消息开销/固定工具开销/估算误差)。
        let known = sections.reduce(0) { $0 + $1.tokens }
        let overhead = max(0, total - known)
        if overhead > 0 {
            sections.append(ContextBillSection(
                id: "overhead",
                title: "消息/工具固定开销",
                symbol: "plus.forwardslash.minus",
                tokens: overhead,
                detail: "消息封装与工具调用固定估算"
            ))
        }

        return ContextBill(
            model: model,
            totalTokens: total,
            contextLimit: contextLimit,
            budget: budget,
            compacted: compacted,
            coveredCount: coveredCount,
            messageCount: view.count,
            sections: sections,
            memoryReceipts: memoryReceipts.isEmpty ? nil : memoryReceipts
        )
    }

    private static func section(_ marker: String, in text: String) -> String? {
        guard let range = text.range(of: marker) else { return nil }
        let rest = text[range.upperBound...]
        if let next = rest.range(of: "\n\n[") {
            return String(rest[..<next.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
