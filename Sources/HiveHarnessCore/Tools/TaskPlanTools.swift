import Foundation

/// 任务计划工具:`todowrite` / `todoread`。
/// 计划按 `(thread_id, persona)` 持久化,写入绑定当前运行的 `runID`,
/// 防止上一轮的模型调用在下一轮里篡改计划。
///
/// `todowrite` 以 revision 做冲突保护,并保留用户编辑过的条目:
/// - 带 `expectedRevision` 时,revision 不匹配返回冲突结果与最新计划;
/// - 未带 revision 但计划最近由用户修改时,也返回冲突结果;
/// - `origin == .user` 的条目,agent 不能覆盖其内容 / 轮次 / 优先级,
///   也不能通过整表写回删除它们。
public enum TaskPlanTools {
    // MARK: - todowrite

    public struct TodoWriteTool: Tool {
        public let name = "todowrite"
        public let spec = ToolSpec(
            name: "todowrite",
            description: """
            Create or update the session's predictive task panel for multi-step work. \
            Include id for existing tasks, and expectedRevision from the latest todoread/prompt. \
            round: 1=current turn, 2=next turn, 3=the turn after. Keep exactly one task \
            in_progress. User edits are authoritative: never delete or overwrite user-authored \
            tasks; if you get a revision conflict, call todoread, merge, and retry.
            """,
            parameters: [
                "type": AnyCodable("object"),
                "properties": AnyCodable([
                    "todos": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "id": [
                                    "type": "string",
                                    "description": "Existing task id from todoread/prompt; omit for a new task.",
                                ],
                                "content": ["type": "string"],
                                "status": [
                                    "type": "string",
                                    "enum": ["pending", "in_progress", "completed", "cancelled"],
                                ],
                                "priority": [
                                    "type": "string",
                                    "enum": ["high", "medium", "low"],
                                ],
                                "round": [
                                    "type": "integer",
                                    "minimum": 1,
                                    "maximum": 12,
                                    "description": "1=current turn, 2=next turn, 3=the turn after.",
                                ],
                            ],
                            "required": ["content", "status", "priority"],
                        ],
                    ],
                    "expectedRevision": [
                        "type": "integer",
                        "description": "Latest plan revision. Include when updating an existing plan; omit only on first creation.",
                    ],
                ]),
                "required": AnyCodable(["todos"]),
            ]
        )

        private let store: SQLiteStore
        private let threadID: String
        private let persona: String
        private let runID: String

        public init(store: SQLiteStore, threadID: String, persona: String, runID: String) {
            self.store = store
            self.threadID = threadID
            self.persona = persona
            self.runID = runID
        }

        public func run(arguments: [String: AnyCodable]) throws -> ToolResult {
            guard let rawItems = arguments["todos"]?.value as? [Any] else {
                throw TaskPlanError.missingTodos
            }
            let parsed = try rawItems.map(Self.parseItem)
            let expectedRevision = arguments["expectedRevision"]?.value as? Int

            do {
                let plan = try store.updateTaskPlan(
                    threadID: threadID,
                    persona: persona,
                    expectedRevision: expectedRevision
                ) { plan in
                    guard plan.running, plan.runID == runID else {
                        throw TaskPlanError.runEnded
                    }
                    if expectedRevision == nil, plan.revision > 0, plan.lastEditedBy == .user {
                        throw TaskPlanError.revisionConflict(plan.revision)
                    }

                    let previousByID = Dictionary(uniqueKeysWithValues: plan.items.map { ($0.id, $0) })
                    let previousByContent = Dictionary(grouping: plan.items, by: { $0.content })
                        .compactMapValues(\.first)
                    var merged: [TaskItem] = []
                    var seen = Set<UUID>()

                    for var item in parsed {
                        var previous = previousByID[item.id]
                        // Agent may omit id when repeating the same text; recover identity by content.
                        if previous == nil, let matched = previousByContent[item.content] {
                            previous = matched
                            item.id = matched.id
                        }
                        if let previous {
                            item.origin = previous.origin
                            if previous.origin == .user {
                                // User-owned edits win; agent may still advance status unless
                                // the user has already finalised it.
                                item.content = previous.content
                                item.priority = previous.priority
                                item.round = previous.round
                                if previous.status == .completed || previous.status == .cancelled {
                                    item.status = previous.status
                                }
                            } else if item.round == nil {
                                item.round = previous.round
                            }
                            merged.append(item)
                            seen.insert(previous.id)
                        } else {
                            merged.append(item)
                            seen.insert(item.id)
                        }
                    }

                    // A full-list write must not delete tasks the user authored or edited.
                    for previous in plan.items where previous.origin == .user && !seen.contains(previous.id) {
                        merged.append(previous)
                    }
                    plan.items = merged
                    plan.lastEditedBy = .agent
                }
                return ToolResult(text: plan.displayText)
            } catch let TaskPlanError.revisionConflict(current) {
                let latest = (try? store.loadTaskPlan(threadID: threadID, persona: persona)) ?? .empty
                return ToolResult(
                    text: """
                    写回冲突:任务计划已被用户修改到 revision \(current),本次整表覆盖已拒绝。
                    先调用 todoread 查看最新计划,保留用户条目与修改,并用最新 revision 重试。
                    \(latest.displayText)
                    """
                )
            }
        }

        private static func parseItem(_ raw: Any) throws -> TaskItem {
            guard let dict = raw as? [String: Any] else { throw TaskPlanError.invalidItem }
            let content = (dict["content"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { throw TaskPlanError.emptyContent }
            guard content.count <= 1000 else { throw TaskPlanError.contentTooLong(content.count) }
            guard let statusRaw = dict["status"] as? String,
                  let status = TaskStatus(rawValue: statusRaw)
            else { throw TaskPlanError.invalidItem }
            let priorityRaw = dict["priority"] as? String ?? TaskPriority.medium.rawValue
            guard let priority = TaskPriority(rawValue: priorityRaw) else {
                throw TaskPlanError.invalidItem
            }
            var id = UUID()
            if let idRaw = dict["id"] as? String, !idRaw.isEmpty {
                guard let parsed = UUID(uuidString: idRaw) else {
                    throw TaskPlanError.invalidItem
                }
                id = parsed
            }
            let round: Int?
            if let rawRound = dict["round"] as? Int {
                guard (1...12).contains(rawRound) else { throw TaskPlanError.invalidRound(rawRound) }
                round = rawRound
            } else {
                round = nil
            }
            return TaskItem(
                id: id,
                content: content,
                status: status,
                priority: priority,
                round: round,
                origin: .agent
            )
        }
    }

    // MARK: - todoread

    public struct TodoReadTool: Tool {
        public let name = "todoread"
        public let spec = ToolSpec(
            name: "todoread",
            description: "Read the current session task plan, including ids, rounds, and revision.",
            parameters: [
                "type": AnyCodable("object"),
                "properties": AnyCodable([:]),
            ]
        )

        private let store: SQLiteStore
        private let threadID: String
        private let persona: String

        public init(store: SQLiteStore, threadID: String, persona: String) {
            self.store = store
            self.threadID = threadID
            self.persona = persona
        }

        public func run(arguments: [String: AnyCodable]) throws -> ToolResult {
            let plan = try store.loadTaskPlan(threadID: threadID, persona: persona)
            return ToolResult(text: plan.displayText)
        }
    }
}
