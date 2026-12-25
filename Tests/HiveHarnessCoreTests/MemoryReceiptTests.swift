import Foundation
@testable import HiveHarnessCore
import Testing

@Suite("记忆注入收据")
struct MemoryReceiptTests {
    @Test("AgentLoop 请求账单记录实际注入的记忆与检索分")
    func loopRecordsInjectedMemory() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "你喜欢冰美式")])
        let memoryID = try fixture.store.addMemory(
            persona: "assistant",
            content: "用户喜欢冰美式咖啡",
            kind: "long_term",
            sourceThread: "thread-source",
            sourceKind: "manual",
            confidence: 1.0
        )
        _ = try await fixture.loop.invoke(message: "冰美式")

        let state = try fixture.store.loadContextState(threadID: "persona:assistant", persona: "assistant")
        let bill = try #require(state.bill)
        let receipts = try #require(bill.memoryReceipts)
        let receipt = try #require(receipts.first { $0.memoryID == memoryID })
        #expect(receipt.contentPreview == "用户喜欢冰美式咖啡")
        #expect(receipt.sourceKind == "manual")
        #expect(receipt.sourceThread == "thread-source")
        #expect(receipt.confidence == 1.0)
        #expect((receipt.score ?? 0) > 0)
    }

    @Test("未被检索命中的记忆不出现在收据里")
    func nonInjectedMemoryAbsent() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "好的")])
        _ = try fixture.store.addMemory(
            persona: "assistant",
            content: "用户喜欢抹茶拿铁",
            kind: "long_term",
            sourceKind: "manual",
            confidence: 1.0
        )
        _ = try await fixture.loop.invoke(message: "冰美式")

        let state = try fixture.store.loadContextState(threadID: "persona:assistant", persona: "assistant")
        let receipts = state.bill?.memoryReceipts ?? []
        #expect(receipts.isEmpty)
    }
}
