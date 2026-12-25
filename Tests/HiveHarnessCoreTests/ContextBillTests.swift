import Foundation
@testable import HiveHarnessCore
import Testing

private func makeBillStore() throws -> SQLiteStore {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-bill-db-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return try SQLiteStore(path: dir.appendingPathComponent("agent.db").path)
}

@Suite("Context Bill")
struct ContextBillTests {
    @Test("Context Bill 分项与总 token 对齐,并随上下文状态持久化")
    func billBreakdown() async throws {
        let store = try makeBillStore()
        let manager = ContextManager(store: store, contextWindow: 32_768, maxOutputTokens: 4_096)
        let dynamic = """
        [长期记忆]
        - 记住 A
        - 记住 B

        [技能索引]
        - 技能 X

        [当前会话任务进度]
        - [pending] 任务 Y
        """
        let toolMessage = ChatMessage(role: .tool, content: .text("工具输出"), toolCallID: "call-1", toolName: "grep")
        let messages: [ChatMessage] = [
            .text(.system, "系统提示"),
            .text(.system, dynamic),
            .text(.user, "帮我检查"),
            .text(.assistant, "先看代码"),
            toolMessage,
        ]
        let tools = [ToolSpec(name: "grep", description: "搜索", parameters: ["type": AnyCodable("object")])]
        let client = MockLLMClient(responses: [])

        let result = try await manager.prepare(
            messages: messages,
            tools: tools,
            threadID: "bill-thread",
            persona: "assistant",
            model: "mock",
            client: client
        )
        let bill = try #require(result.state.bill)
        #expect(bill.model == "mock")
        #expect(bill.totalTokens == result.state.estimatedTokens)
        #expect(bill.messageCount == result.messages.count)
        #expect(bill.sections.reduce(0) { $0 + $1.tokens } == bill.totalTokens)
        let ids = Set(bill.sections.map(\.id))
        #expect(ids.contains("system"))
        #expect(ids.contains("memory"))
        #expect(ids.contains("skills"))
        #expect(ids.contains("plan"))
        #expect(ids.contains("history"))
        #expect(ids.contains("toolResults"))
        #expect(ids.contains("toolSpecs"))
        let memory = try #require(bill.sections.first { $0.id == "memory" })
        #expect(memory.count == 2)
        #expect(memory.detail.contains("记住 A"))
        let skills = try #require(bill.sections.first { $0.id == "skills" })
        #expect(skills.count == 1)
        let plan = try #require(bill.sections.first { $0.id == "plan" })
        #expect(plan.count == 1)
        let toolResults = try #require(bill.sections.first { $0.id == "toolResults" })
        #expect(toolResults.count == 1)
        #expect(toolResults.detail.contains("grep"))
        #expect(!bill.compacted)

        let persisted = try store.loadContextState(threadID: "bill-thread", persona: "assistant")
        #expect(persisted.bill == bill)
    }

    @Test("记忆注入收据随 Context Bill 持久化")
    func memoryReceiptsPersisted() async throws {
        let store = try makeBillStore()
        let manager = ContextManager(store: store, contextWindow: 32_768, maxOutputTokens: 4_096)
        let memory = MemoryItem(
            id: 42,
            persona: "p",
            kind: "long_term",
            content: "用户喜欢冰美式咖啡",
            metadata: nil,
            score: 0.82,
            createdAt: "2026-12-26T00:00:00Z",
            sourceThread: "thread-1",
            sourceKind: "auto",
            confidence: 0.8
        )
        let receipt = MemoryReceipt(memory: memory)
        let result = try await manager.prepare(
            messages: [
                ChatMessage.text(.system, "系统提示"),
                ChatMessage.text(.system, "[长期记忆]\n- 用户喜欢冰美式咖啡"),
                ChatMessage.text(.user, "我喝什么?"),
            ],
            tools: [],
            threadID: "bill-receipts",
            persona: "p",
            model: "mock",
            client: MockLLMClient(responses: []),
            memoryReceipts: [receipt]
        )
        let bill = try #require(result.state.bill)
        let receipts = try #require(bill.memoryReceipts)
        #expect(receipts == [receipt])
        #expect(receipts.first?.memoryID == 42)
        #expect(receipts.first?.contentPreview == "用户喜欢冰美式咖啡")
        #expect(receipts.first?.sourceKind == "auto")
        let persisted = try store.loadContextState(threadID: "bill-receipts", persona: "p")
        #expect(persisted.bill?.memoryReceipts == [receipt])
    }

    @Test("压缩后 Context Bill 包含摘要分项")
    func billIncludesSummary() async throws {
        let store = try makeBillStore()
        let manager = ContextManager(store: store, contextWindow: 4_000, maxOutputTokens: 500)
        var history: [ChatMessage] = []
        for turn in 0..<3 {
            history.append(.text(.user, String(repeating: "用", count: 500) + " \(turn)"))
            history.append(.text(.assistant, String(repeating: "答", count: 500) + " \(turn)"))
        }
        history.append(.text(.user, "最新问题"))
        let client = MockLLMClient(responses: [LLMResponse(content: "摘要:上下文账单测试")])
        let result = try await manager.prepare(
            messages: [ChatMessage.text(.system, "系统提示")] + history,
            tools: [],
            threadID: "bill-summary",
            persona: "assistant",
            model: "mock",
            client: client
        )
        let bill = try #require(result.state.bill)
        #expect(bill.compacted)
        #expect(bill.coveredCount == result.state.coveredCount)
        let summary = try #require(bill.sections.first { $0.id == "summary" })
        #expect(summary.detail.contains("上下文账单测试"))
        #expect(bill.sections.reduce(0) { $0 + $1.tokens } == bill.totalTokens)
    }

    @Test("旧 session_context JSON 缺少 bill 仍可读取")
    func legacyContextDecodes() throws {
        let json = """
        {"summary":"","coveredCount":0,"prefixHash":"","estimatedTokens":12,"contextLimit":32768,"budget":28672,"usagePercent":0.03,"prunedTools":0,"model":"mock"}
        """
        let state = try JSONDecoder().decode(SessionContextState.self, from: Data(json.utf8))
        #expect(state.bill == nil)
        #expect(state.estimatedTokens == 12)
        #expect(state.model == "mock")
    }
}
