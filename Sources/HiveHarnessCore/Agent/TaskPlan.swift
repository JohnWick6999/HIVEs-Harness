import Foundation

/// 任务状态,原始值与上游 `todowrite` / 前端保持一致。
public enum TaskStatus: String, Codable, Sendable, Equatable, CaseIterable {
    case pending
    case inProgress = "in_progress"
    case completed
    case cancelled
}

/// 任务优先级。
public enum TaskPriority: String, Codable, Sendable, Equatable, CaseIterable {
    case high
    case medium
    case low
}

/// 任务最近一次编辑来源。用户编辑过的条目在生产计划时受保护。
public enum TaskOrigin: String, Codable, Sendable, Equatable {
    case agent
    case user
}

/// 会话任务计划中的一项。
public struct TaskItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var content: String
    public var status: TaskStatus
    public var priority: TaskPriority
    /// 预测轮次:1 = 当前轮,2 = 下一轮,3 = 再下一轮;nil 兼容旧计划,按当前轮展示。
    public var round: Int?
    /// 最近编辑来源。user 条目在 agent 全量写回时保留其内容/轮次/优先级。
    public var origin: TaskOrigin

    public init(
        id: UUID = UUID(),
        content: String,
        status: TaskStatus = .pending,
        priority: TaskPriority = .medium,
        round: Int? = nil,
        origin: TaskOrigin = .agent
    ) {
        self.id = id
        self.content = content
        self.status = status
        self.priority = priority
        self.round = round
        self.origin = origin
    }

    enum CodingKeys: String, CodingKey {
        case id, content, status, priority, round, origin
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        content = try container.decode(String.self, forKey: .content)
        status = try container.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .pending
        priority = try container.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .medium
        round = try container.decodeIfPresent(Int.self, forKey: .round)
        origin = try container.decodeIfPresent(TaskOrigin.self, forKey: .origin) ?? .agent
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(content, forKey: .content)
        try container.encode(status, forKey: .status)
        try container.encode(priority, forKey: .priority)
        try container.encodeIfPresent(round, forKey: .round)
        try container.encode(origin, forKey: .origin)
    }

    public static func roundTitle(_ round: Int?) -> String {
        switch round ?? 1 {
        case 1: return "本轮"
        case 2: return "下一轮"
        case 3: return "再下一轮"
        default: return "第 \(round ?? 1) 轮"
        }
    }
}

/// 任务计划校验失败原因。
public enum TaskPlanError: Error, Sendable, Equatable {
    case tooManyItems(Int)
    case emptyContent
    case contentTooLong(Int)
    case multipleInProgress
    case missingTodos
    case invalidItem
    case invalidRound(Int)
    case revisionConflict(Int)
    case runEnded
}

extension TaskPlanError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .tooManyItems(let count): return "任务列表最多 50 项,当前 \(count) 项"
        case .emptyContent: return "任务内容不能为空"
        case .contentTooLong(let count): return "任务内容过长(\(count) 字,上限 1000)"
        case .multipleInProgress: return "同一时间只能有一个正在执行的任务"
        case .missingTodos: return "缺少 todos 参数,且必须是数组"
        case .invalidItem: return "任务项格式无效"
        case .invalidRound(let round): return "预测轮次 \(round) 无效(允许 1–12)"
        case .revisionConflict(let current): return "任务计划已被更新(当前 revision \(current)),请重新读取后再修改"
        case .runEnded: return "本轮任务已经结束,无法更新任务计划"
        }
    }
}

/// 会话级任务计划,按 `(thread_id, persona)` 持久化。
/// `runID` 绑定当前这一轮 Agent 执行,防止上一轮的工具调用串写计划。
public struct TaskPlan: Codable, Sendable, Equatable {
    public var items: [TaskItem]
    public var running: Bool
    public var runID: String
    /// 每次用户或 agent 写回递增;用于实时同步与乐观并发控制。
    public var revision: Int
    /// 最近一次写回来源。运行中的 AgentLoop 据此区分用户编辑并注入最新计划。
    public var lastEditedBy: TaskOrigin
    /// 已完成/已取消并被轮次滚动归档的历史任务;保留回看,不进入当前计划。
    public var archived: [TaskItem]

    public init(
        items: [TaskItem] = [],
        running: Bool = false,
        runID: String = "",
        revision: Int = 0,
        lastEditedBy: TaskOrigin = .agent,
        archived: [TaskItem] = []
    ) {
        self.items = items
        self.running = running
        self.runID = runID
        self.revision = revision
        self.lastEditedBy = lastEditedBy
        self.archived = archived
    }

    public static let empty = TaskPlan()

    enum CodingKeys: String, CodingKey {
        case items, running, runID, revision, lastEditedBy, archived
    }

    /// 兼容旧版 task_plans JSON:缺少的新字段使用默认值,不丢旧计划。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([TaskItem].self, forKey: .items) ?? []
        running = try container.decodeIfPresent(Bool.self, forKey: .running) ?? false
        runID = try container.decodeIfPresent(String.self, forKey: .runID) ?? ""
        revision = try container.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        lastEditedBy = try container.decodeIfPresent(TaskOrigin.self, forKey: .lastEditedBy) ?? .agent
        archived = try container.decodeIfPresent([TaskItem].self, forKey: .archived) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(items, forKey: .items)
        try container.encode(running, forKey: .running)
        try container.encode(runID, forKey: .runID)
        try container.encode(revision, forKey: .revision)
        try container.encode(lastEditedBy, forKey: .lastEditedBy)
        try container.encode(archived, forKey: .archived)
    }

    /// 校验并返回自身(顺序:数量 → 内容 → 并发状态)。
    @discardableResult
    public func validated() throws -> TaskPlan {
        guard items.count <= 50 else { throw TaskPlanError.tooManyItems(items.count) }
        for item in items {
            let trimmed = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw TaskPlanError.emptyContent }
            guard trimmed.count <= 1000 else { throw TaskPlanError.contentTooLong(trimmed.count) }
            if let round = item.round, !(1...12).contains(round) {
                throw TaskPlanError.invalidRound(round)
            }
        }
        guard items.filter({ $0.status == .inProgress }).count <= 1 else {
            throw TaskPlanError.multipleInProgress
        }
        return self
    }

    public var completedCount: Int {
        items.filter { $0.status == .completed }.count
    }

    public var progressText: String {
        "\(completedCount)/\(items.count)"
    }

    /// 批量完成当前未结束的任务(待办/进行中);已完成/取消项保持原状。
    public mutating func completeAllActive() {
        for index in items.indices where items[index].status == .pending || items[index].status == .inProgress {
            items[index].status = .completed
            items[index].origin = .user
        }
    }

    /// 批量取消当前未结束的任务(待办/进行中);已完成项保持原状。
    public mutating func cancelAllActive() {
        for index in items.indices where items[index].status == .pending || items[index].status == .inProgress {
            items[index].status = .cancelled
            items[index].origin = .user
        }
    }

    /// 在同一预计轮次内上移/下移一项任务(不跨轮次)。返回是否发生移动。
    @discardableResult
    public mutating func moveItem(_ id: UUID, direction: Int) -> Bool {
        guard direction != 0, let current = items.firstIndex(where: { $0.id == id }) else { return false }
        let round = items[current].round ?? 1
        let peers = items.indices.filter { (items[$0].round ?? 1) == round }
        guard let position = peers.firstIndex(of: current) else { return false }
        let target = position + (direction < 0 ? -1 : 1)
        guard peers.indices.contains(target) else { return false }
        let other = peers[target]
        items.swapAt(current, other)
        if let moved = items.firstIndex(where: { $0.id == id }) {
            items[moved].origin = .user
        }
        return true
    }

    /// 成功结束一轮后滚动预测:归档完成/取消项,把下一轮预测提前一轮。
    /// 失败/取消的回合不调用此方法,避免未完成步骤被提前或错误归档。
    public mutating func rolloverAfterCompletedRun() {
        let finalized = items.filter { $0.status == .completed || $0.status == .cancelled }
        if !finalized.isEmpty {
            archived.append(contentsOf: finalized)
            if archived.count > 200 { archived = Array(archived.suffix(200)) }
            items.removeAll { $0.status == .completed || $0.status == .cancelled }
        }
        for index in items.indices {
            let round = items[index].round ?? 1
            items[index].round = max(1, round - 1)
        }
        revision += 1
        lastEditedBy = .agent
    }

    /// 注入系统提示词的任务进度文本;空计划返回空串。
    /// 包含 id / round / revision,便于 agent 合并用户编辑与预测后续轮次。
    public var promptText: String {
        guard !items.isEmpty else { return "" }
        let lines = items.map { item in
            let round = item.round.map(String.init) ?? "1"
            return "- [\(item.status.rawValue)] [id=\(item.id.uuidString)] [round=\(round)] \(item.content)"
        }
        return "[当前会话任务进度]\n"
            + "(revision=\(revision); round 1=本轮, 2=下一轮; 用户可实时修改)\n"
            + lines.joined(separator: "\n")
    }

    /// 工具结果中的可读列表。
    public var displayText: String {
        guard !items.isEmpty else {
            return "当前没有任务计划。(revision=\(revision))"
        }
        let lines = items.map { item in
            let round = item.round.map(String.init) ?? "1"
            return "- [\(item.status.rawValue)] [id=\(item.id.uuidString)] [round=\(round)] \(item.content)"
        }
        return (["任务进度 \(progressText) (revision \(revision))"] + lines)
            .joined(separator: "\n")
    }
}
