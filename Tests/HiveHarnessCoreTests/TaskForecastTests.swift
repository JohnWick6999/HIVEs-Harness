import Foundation
@testable import HiveHarnessCore
import Testing

private func makeForecastStore() throws -> SQLiteStore {
    let dbDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hiveharness-forecast-db-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
    return try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
}

private func todoArguments(
    expectedRevision: Int?,
    items: [[String: Any]]
) -> [String: AnyCodable] {
    var args: [String: AnyCodable] = ["todos": AnyCodable(items)]
    if let expectedRevision { args["expectedRevision"] = AnyCodable(expectedRevision) }
    return args
}

@Suite("预测任务面板")
struct TaskForecastTests {
    @Test("旧版 task_plans JSON 缺少新字段时仍能读取")
    func legacyDecodeDefaults() throws {
        let id = UUID().uuidString
        let json = """
        {"items":[{"id":"\(id)","content":"旧任务","status":"pending","priority":"medium"}],"running":false,"runID":""}
        """
        let plan = try JSONDecoder().decode(TaskPlan.self, from: Data(json.utf8))
        #expect(plan.items.count == 1)
        #expect(plan.items[0].content == "旧任务")
        #expect(plan.revision == 0)
        #expect(plan.lastEditedBy == .agent)
        #expect(plan.items[0].origin == .agent)
        #expect(plan.items[0].round == nil)
        #expect(plan.archived.isEmpty)
    }

    @Test("todowrite: revision 冲突返回最新计划; 用户编辑与用户任务被保留")
    func agentMergePreservesUserEdits() throws {
        let store = try makeForecastStore()
        let oldID = UUID()
        let old = TaskItem(
            id: oldID,
            content: "原任务",
            status: .pending,
            priority: .high,
            round: 1,
            origin: .user
        )
        let userAdded = TaskItem(
            content: "用户新任务",
            status: .pending,
            priority: .medium,
            round: 2,
            origin: .user
        )
        try store.saveTaskPlan(
            TaskPlan(items: [old, userAdded], running: true, runID: "run-1", revision: 5, lastEditedBy: .user),
            threadID: "t",
            persona: "p"
        )
        let tool = TaskPlanTools.TodoWriteTool(store: store, threadID: "t", persona: "p", runID: "run-1")
        let payload = [
            ["id": oldID.uuidString, "content": "agent 改写的旧内容", "status": "in_progress", "priority": "low", "round": 1] as [String: Any],
            ["content": "agent 新任务", "status": "pending", "priority": "high", "round": 3] as [String: Any],
        ]

        // Stale or missing revision: refuse the whole replacement, keep plan.
        let stale = try tool.run(arguments: todoArguments(expectedRevision: 4, items: payload))
        #expect(stale.text.contains("写回冲突"))
        #expect(stale.text.contains("用户新任务"))
        #expect(try store.loadTaskPlan(threadID: "t", persona: "p").revision == 5)

        let noRevision = try tool.run(arguments: todoArguments(expectedRevision: nil, items: payload))
        #expect(noRevision.text.contains("写回冲突"))
        #expect(try store.loadTaskPlan(threadID: "t", persona: "p").revision == 5)

        // Fresh revision: IDs/origin/round merge and user-owned items survive.
        let merged = try tool.run(arguments: todoArguments(expectedRevision: 5, items: payload))
        #expect(!merged.text.contains("写回冲突"))
        let plan = try store.loadTaskPlan(threadID: "t", persona: "p")
        #expect(plan.revision == 6)
        #expect(plan.lastEditedBy == .agent)
        #expect(plan.items.count == 3)
        let oldAfter = try #require(plan.items.first { $0.id == oldID })
        #expect(oldAfter.content == "原任务")
        #expect(oldAfter.priority == .high)
        #expect(oldAfter.round == 1)
        #expect(oldAfter.status == .inProgress)
        #expect(oldAfter.origin == .user)
        #expect(plan.items.contains { $0.content == "用户新任务" && $0.origin == .user })
        let newAgent = try #require(plan.items.first { $0.content == "agent 新任务" })
        #expect(newAgent.round == 3)
        #expect(newAgent.origin == .agent)
    }

    @Test("成功回合滚动: 完成/取消归档, 下一轮预测前移")
    func rolloverArchivesAndShifts() {
        var plan = TaskPlan(
            items: [
                TaskItem(content: "本轮完成", status: .completed, round: 1),
                TaskItem(content: "本轮取消", status: .cancelled, round: 1),
                TaskItem(content: "下轮待办", status: .pending, round: 2),
                TaskItem(content: "再下轮待办", status: .pending, round: 3),
            ],
            revision: 3,
            lastEditedBy: .user
        )
        plan.rolloverAfterCompletedRun()
        #expect(plan.revision == 4)
        #expect(plan.lastEditedBy == .agent)
        #expect(plan.archived.map(\.content) == ["本轮完成", "本轮取消"])
        #expect(plan.items.map(\.content) == ["下轮待办", "再下轮待办"])
        #expect(plan.items.map(\.round) == [1, 2])
    }

    @Test("同轮次内上移/下移任务, 不跨轮")
    func moveWithinRound() {
        let a = TaskItem(content: "A", round: 1, origin: .agent)
        let b = TaskItem(content: "B", round: 1, origin: .agent)
        let c = TaskItem(content: "C", round: 2, origin: .agent)
        let d = TaskItem(content: "D", round: 2, origin: .agent)
        var plan = TaskPlan(items: [a, b, c, d])
        let movedUp = plan.moveItem(b.id, direction: -1)
        #expect(movedUp)
        #expect(plan.items.map(\.content) == ["B", "A", "C", "D"])
        let movedPastTop = plan.moveItem(b.id, direction: -1)
        #expect(!movedPastTop)
        let movedDUp = plan.moveItem(d.id, direction: -1)
        #expect(movedDUp)
        #expect(plan.items.map(\.content) == ["B", "A", "D", "C"])
        let movedPastBottom = plan.moveItem(c.id, direction: 1)
        #expect(!movedPastBottom)
        #expect(plan.items.first { $0.id == b.id }?.origin == .user)
    }

    @Test("批量完成/取消只作用于未结束任务")
    func bulkStatusUpdates() {
        var plan = TaskPlan(items: [
            TaskItem(content: "待办", status: .pending, round: 1),
            TaskItem(content: "进行中", status: .inProgress, round: 1),
            TaskItem(content: "已完成", status: .completed, round: 2),
            TaskItem(content: "已取消", status: .cancelled, round: 2),
        ])
        plan.completeAllActive()
        #expect(plan.items.map(\.status) == [.completed, .completed, .completed, .cancelled])
        #expect(plan.items[0].origin == .user)
        #expect(plan.items[1].origin == .user)
        #expect(plan.items[2].origin == .agent)

        var other = TaskPlan(items: [
            TaskItem(content: "待办", status: .pending, round: 1),
            TaskItem(content: "已完成", status: .completed, round: 2),
        ])
        other.cancelAllActive()
        #expect(other.items.map(\.status) == [.cancelled, .completed])
        #expect(other.items[0].origin == .user)
    }

    @Test("AgentLoop 成功时滚动计划; 失败时不滚动")
    func rolloverOnlyOnSuccess() async throws {
        let store = try makeForecastStore()
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-roll-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let seed = TaskPlan(
            items: [
                TaskItem(content: "已完成步骤", status: .completed, round: 1),
                TaskItem(content: "下一轮步骤", status: .pending, round: 2),
            ],
            running: false,
            runID: "",
            revision: 1
        )
        try store.saveTaskPlan(seed, threadID: "t-roll", persona: "assistant")

        struct FailingClient: LLMClient {
            func chat(messages: [ChatMessage], tools: [ToolSpec]?) async throws -> LLMResponse {
                throw LLMError.invalidResponse
            }
            func stream(messages: [ChatMessage], tools: [ToolSpec]?) -> AsyncThrowingStream<LLMStreamChunk, Error> {
                AsyncThrowingStream { $0.finish(throwing: LLMError.invalidResponse) }
            }
            func embed(text: String) async throws -> [Double]? { nil }
        }

        let failing = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: FailingClient()
        )
        await #expect(throws: Error.self) {
            _ = try await failing.invoke(message: "失败测试", threadID: "t-roll")
        }
        var afterFailure = try store.loadTaskPlan(threadID: "t-roll", persona: "assistant")
        #expect(afterFailure.archived.isEmpty)
        #expect(afterFailure.items.map(\.round) == [1, 2])
        #expect(afterFailure.running == false)

        let mock = MockLLMClient(responses: [LLMResponse(content: "完成")])
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: mock
        )
        _ = try await loop.invoke(message: "继续", threadID: "t-roll")
        let afterSuccess = try store.loadTaskPlan(threadID: "t-roll", persona: "assistant")
        #expect(afterSuccess.archived.map(\.content) == ["已完成步骤"])
        #expect(afterSuccess.items.map(\.content) == ["下一轮步骤"])
        #expect(afterSuccess.items.map(\.round) == [1])
        #expect(afterSuccess.running == false)
        #expect(afterSuccess.revision == 2)
    }

    @Test("运行前用户预建计划进入首轮动态上下文")
    func preRunSeedReachesFirstRequest() async throws {
        let store = try makeForecastStore()
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-seed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let seed = TaskItem(content: "用户预先计划", status: .pending, priority: .high, round: 2, origin: .user)
        try store.saveTaskPlan(
            TaskPlan(items: [seed], running: false, runID: "", revision: 1, lastEditedBy: .user),
            threadID: "t-seed",
            persona: "assistant"
        )
        let mock = MockLLMClient(responses: [LLMResponse(content: "收到")])
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: mock
        )
        _ = try await loop.invoke(message: "按计划继续", threadID: "t-seed")
        let request = try #require(mock.capturedMessages().first)
        #expect(request.contains {
            $0.role == .system
                && $0.content.plainText.contains("用户预先计划")
                && $0.content.plainText.contains("round=2")
        })
        let stored = try store.loadTaskPlan(threadID: "t-seed", persona: "assistant")
        #expect(stored.items.count == 1)
        #expect(stored.running == false)
    }

    @Test("AgentLoop: 用户在工具执行中编辑计划, 下一模型步骤收到最新计划")
    func midRunUserEditReachesNextRound() async throws {
        let store = try makeForecastStore()
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-forecast-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)

        struct UserEditTool: Tool {
            let store: SQLiteStore
            let name = "todowrite"
            let spec = ToolSpec(name: "todowrite", description: "test user edit", parameters: [:])
            func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
                try store.updateTaskPlan(threadID: "t-plan", persona: "assistant") { plan in
                    plan.items = [
                        TaskItem(content: "用户实时插入的任务", status: .inProgress, priority: .high, round: 1, origin: .user)
                    ]
                    plan.lastEditedBy = .user
                }
                return ToolResult(text: "用户编辑已记录")
            }
        }

        let mock = MockLLMClient(
            responses: [],
            streamResponses: [
                [LLMStreamChunk(delta: "", toolCallAccumulator: [ToolCall(name: "todowrite", arguments: "{}")])],
                [LLMStreamChunk(delta: "已按用户新计划处理")],
            ]
        )
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: mock,
            extraTools: [UserEditTool(store: store)]
        )

        var plans: [TaskPlan] = []
        var reply = ""
        for try await event in await loop.stream(message: "先做个计划", threadID: "t-plan") {
            if case .planUpdated(let plan) = event { plans.append(plan) }
            if case .finished(let result) = event { reply = result.reply }
        }

        #expect(reply == "已按用户新计划处理")
        #expect(plans.contains { $0.items.contains { $0.content == "用户实时插入的任务" } })
        let requests = mock.capturedMessages()
        #expect(requests.count >= 2)
        let second = try #require(requests.last)
        #expect(second.contains { $0.role == .system && $0.content.plainText.contains("[用户更新了任务面板]") })
        #expect(second.contains { $0.role == .system && $0.content.plainText.contains("用户实时插入的任务") })

        let stored = try store.loadTaskPlan(threadID: "t-plan", persona: "assistant")
        #expect(stored.items.contains { $0.content == "用户实时插入的任务" && $0.origin == .user })
        #expect(stored.running == false)
    }
}
