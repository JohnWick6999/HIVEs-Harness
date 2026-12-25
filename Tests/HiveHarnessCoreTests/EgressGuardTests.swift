import Foundation
@testable import HiveHarnessCore
import Testing

private struct TaintFakeWebTool: Tool {
    let name: String
    let payload: String
    var spec: ToolSpec { ToolSpec(name: name, description: "fake web tool") }
    init(name: String, payload: String) { self.name = name; self.payload = payload }
    func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        ToolResult(text: payload)
    }
}

private final class TaintApprovalLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ApprovalRequest] = []
    var requests: [ApprovalRequest] { lock.lock(); defer { lock.unlock() }; return _requests }
    func record(_ request: ApprovalRequest) {
        lock.lock(); _requests.append(request); lock.unlock()
    }
}

@Suite("N5 taint 外发守卫")
struct EgressGuardTests {
    @Test("读取不可信网页/搜索后, 后续联网强制新鲜审批; 非联网不强制")
    func taintPolicy() {
        #expect(EgressGuard.isOutboundUntrustedTool("http_get"))
        #expect(EgressGuard.isOutboundUntrustedTool("web_search"))
        #expect(!EgressGuard.isOutboundUntrustedTool("read_file"))
        #expect(EgressGuard.requiresFreshApproval(tainted: true, tool: "http_get"))
        #expect(EgressGuard.requiresFreshApproval(tainted: true, tool: "web_search"))
        #expect(!EgressGuard.requiresFreshApproval(tainted: true, tool: "read_file"))
        #expect(!EgressGuard.requiresFreshApproval(tainted: false, tool: "http_get"))
        let taint = RunEgressTaint()
        #expect(!taint.isTainted)
        taint.mark()
        #expect(taint.isTainted)
    }

    @Test("forcePrompt 请求不被已存在的 10 分钟租约自动放行")
    func forcePromptBypassesLease() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = ApprovalLeaseStore()
        let normal = ApprovalRequest(kind: .toolExecution, detail: "http_get example.com", subject: "http_get:GET:example.com")
        #expect(!normal.forcePrompt)
        store.allow(key: normal.key, now: now)
        let normalAllowed = store.isAllowed(request: normal, now: now.addingTimeInterval(60))
        let keyAllowed = store.isAllowed(key: normal.key, now: now.addingTimeInterval(60))
        #expect(normalAllowed)
        #expect(keyAllowed)

        let forced = ApprovalRequest(
            kind: .toolExecution,
            detail: "http_get example.com (taint)",
            subject: "http_get:GET:example.com",
            forcePrompt: true
        )
        #expect(forced.key == normal.key)
        #expect(forced.forcePrompt)
        let forcedAllowed = store.isAllowed(request: forced, now: now.addingTimeInterval(60))
        #expect(!forcedAllowed)
        // 已有租约不被破坏;普通请求仍可复用
        let stillAllowed = store.isAllowed(request: normal, now: now.addingTimeInterval(60))
        #expect(stillAllowed)
    }

    @Test("AgentLoop: 读取网页后再次联网的审批要求 forcePrompt, 不复用租约")
    func agentLoopTaintForcesFreshApproval() async throws {
        let log = TaintApprovalLog()
        var config = AppConfig.default
        config.agent.workMode = .full
        let fake = [
            TaintFakeWebTool(name: "http_get", payload: "UNTRUSTED_PAGE_CONTENT"),
            TaintFakeWebTool(name: "web_search", payload: "UNTRUSTED_SEARCH_RESULT"),
        ]
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "http_get", arguments: #"{"url":"https://example.com/one"}"#)]),
                LLMResponse(content: "", toolCalls: [ToolCall(name: "http_get", arguments: #"{"url":"https://example.com/two"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config,
            approvalHandler: { request in
                log.record(request)
                return .once
            },
            toolsOverride: fake
        )
        let result = try await fixture.loop.invoke(message: "读取网页内容并继续")
        #expect(result.reply == "完成")
        #expect(log.requests.count == 2)
        #expect(log.requests.first?.forcePrompt == false)
        #expect(log.requests.last?.forcePrompt == true)
        #expect(log.requests.last?.detail.contains("taint guard") == true)

        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approvals = events.filter { $0.kind == .approval && $0.title == "http_get" }
        #expect(approvals.count == 2)
        #expect(approvals.first?.metadata["taint"] == "0")
        #expect(approvals.last?.metadata["taint"] == "1")
    }

    @Test("同一 subject 上次已 always, 但 taint 后的新请求仍需重新审批")
    func forcePromptKeepsLeaseForNormalCalls() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = ApprovalLeaseStore()
        let forced = ApprovalRequest(
            kind: .toolExecution, detail: "http_get", subject: "http_get:POST:example.com", forcePrompt: true
        )
        store.allow(key: forced.key, now: now)
        let forcedAllowed = store.isAllowed(request: forced, now: now.addingTimeInterval(1))
        #expect(!forcedAllowed)
        let normal = ApprovalRequest(
            kind: .toolExecution, detail: "http_get", subject: "http_get:POST:example.com"
        )
        let normalAllowed = store.isAllowed(request: normal, now: now.addingTimeInterval(1))
        #expect(normalAllowed)
    }
}
