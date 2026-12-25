import Foundation
@testable import HiveHarnessCore
import Testing

private func switchUsage(_ prompt: Int) -> LLMUsage {
    LLMUsage(promptTokens: prompt, completionTokens: 0, totalTokens: prompt)
}

private func switchConfig(fallback: String? = "m2", action: String = "switch") -> AppConfig {
    var config = AppConfig.default
    config.providers = [
        "local": ProviderConfig(id: "local", name: "Local", type: "ollama", baseURL: "http://127.0.0.1:11434"),
    ]
    config.models = [
        "m1": ModelConfig(id: "m1", provider: "local", model: "model-one", contextWindow: 8192, maxOutputTokens: 1024, autoContextWindow: false),
        "m2": ModelConfig(id: "m2", provider: "local", model: "model-two", contextWindow: 8192, maxOutputTokens: 1024, autoContextWindow: false),
    ]
    config.modelGroups = [
        "default": ModelGroup(id: "default", name: "默认", purpose: "agent", models: ["m1", "m2"])
    ]
    config.defaultModelGroup = "default"
    config.cost = CostSettings(
        enabled: true, budgetUSD: 0.5, period: "daily",
        prices: [
            "m1": ModelPrice(inputPerMillion: 1.0, outputPerMillion: 0),
            "m2": ModelPrice(inputPerMillion: 0, outputPerMillion: 0),
        ],
        onBudgetExceeded: action, fallbackModelID: fallback
    )
    config.agent.maxRounds = 4
    return config
}

private final class SwitchMocks: @unchecked Sendable {
    let primary: MockLLMClient
    let fallback: MockLLMClient
    init(primary: MockLLMClient, fallback: MockLLMClient) {
        self.primary = primary
        self.fallback = fallback
    }
}

private func makeSwitchLoop(config: AppConfig) throws -> (loop: AgentLoop, store: SQLiteStore, workspace: URL, ledger: URL, mocks: SwitchMocks) {
    let ws = FileManager.default.temporaryDirectory.appendingPathComponent("hive-switch-ws-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
    let dbDir = FileManager.default.temporaryDirectory.appendingPathComponent("hive-switch-db-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
    let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
    let ledger = FileManager.default.temporaryDirectory.appendingPathComponent("hive-switch-ledger-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: ledger, withIntermediateDirectories: true)
    let primary = MockLLMClient(responses: [
        LLMResponse(
            content: "",
            toolCalls: [ToolCall(name: "list_dir", arguments: #"{"path":"."}"#)],
            usage: switchUsage(1_000_000) // $1.0 > $0.5 budget
        ),
        LLMResponse(content: "主模型不应被第二次调用"),
    ])
    let fallback = MockLLMClient(responses: [
        LLMResponse(content: "降级模型完成", usage: switchUsage(100)),
    ])
    let mocks = SwitchMocks(primary: primary, fallback: fallback)
    let keychain = KeychainStore(service: "com.hiveharness.switch.\(UUID().uuidString)")
    let loop = AgentLoop(
        store: store,
        config: config,
        keychain: keychain,
        personas: PersonaStore(),
        workspace: ws,
        clientFactory: { resolved in
            resolved.id == "m2" ? fallback as any LLMClient : primary as any LLMClient
        },
        costLedgerDirectory: ledger
    )
    return (loop, store, ws, ledger, mocks)
}

@Suite("COST-2 成本超限自动切换降级模型")
struct CostSwitchTests {
    @Test("switch: 超预算自动切到 fallback 继续; 保留本轮工具; 记录切换事件/成本; 账本与最终 activeModel")
    func autoSwitchContinues() async throws {
        let config = switchConfig()
        let fixture = try makeSwitchLoop(config: config)
        defer {
            try? FileManager.default.removeItem(at: fixture.workspace)
            try? FileManager.default.removeItem(at: fixture.ledger)
        }
        let result = try await fixture.loop.invoke(message: "列出目录并总结")
        #expect(result.success)
        #expect(result.engine == "tool-loop", "must not pause when fallback switches")
        #expect(result.reply == "降级模型完成")
        #expect(result.activeModel == "m2")
        #expect(result.modelCalls == 2, "primary round + fallback round")
        #expect(result.usage.promptTokens == 1_000_100)
        #expect(fixture.mocks.primary.capturedMessages().count == 1, "primary only called once")
        #expect(fixture.mocks.fallback.capturedMessages().count == 1, "fallback called once")
        // 原请求的工具仍执行(下一轮 fallback 基于工具结果继续)
        #expect(result.trace.count == 1)
        #expect(result.trace.first?.tool == "list_dir")
        // fallback 第二轮消息包含切换系统提示与工具结果
        let fallbackMessages = fixture.mocks.fallback.capturedMessages().first ?? []
        #expect(fallbackMessages.contains { $0.role == .system && $0.content.plainText.contains("成本降级") })

        let runs = try fixture.store.listRuns(persona: "assistant", limit: 5)
        let run = try #require(runs.first)
        #expect(run.status == .completed)
        #expect(run.events.contains { $0.kind == .cost && $0.title == "成本降级切换" && $0.ok == true })
        let switchEvent = try #require(run.events.first { $0.title == "成本降级切换" })
        #expect(switchEvent.metadata["from_model"] == "m1")
        #expect(switchEvent.metadata["to_model"] == "m2")
        #expect(run.events.contains { $0.kind == .model && $0.title == "m2" })
        #expect(run.events.contains { $0.kind == .model && $0.title == "m1" })

        let governor = CostGovernor(configuration: config.cost, ledgerDirectory: fixture.ledger)
        let report = governor.report()
        #expect(report.runCount == 1)
        #expect(abs(report.spentUSD - 1.0) < 0.0001, "cost ledger keeps actual primary spend; fallback $0; got \(report.spentUSD)")
        #expect(report.byModel.first?.model == "m1", "billing model records primary; actual cost includes fallback")
        #expect(result.costUSD != nil)
        #expect(abs((result.costUSD ?? 0) - 1.0) < 0.0001)
        #expect(result.costPriced == true)
        #expect(governor.remainingBudget() == 0)

        // 后续 run 的 pre-gate 仍会阻止(预算已耗尽),但本 run 已用降级模型完成
        do {
            _ = try await fixture.loop.invoke(message: "再试一次")
            Issue.record("second run should be blocked by pre-gate")
        } catch {
            // 预期:budgetExceeded 预检错误
            #expect(error.localizedDescription.contains("预算"))
        }
    }

    @Test("switch 但 fallback 缺失/未配置: 回退为暂停并提示; 不调用第二次模型")
    func missingFallbackPauses() async throws {
        for fallback in [nil, "no-such-model"] as [String?] {
            var config = switchConfig(fallback: fallback, action: "switch")
            config.cost.budgetUSD = 0.5
            // 只保留 m1 在默认组,且 fallback 不可解析 → 无可用降级模型
            if fallback == "no-such-model" {
                config.cost.fallbackModelID = fallback
            }
            let fixture = try makeSwitchLoop(config: config)
            defer { try? FileManager.default.removeItem(at: fixture.workspace); try? FileManager.default.removeItem(at: fixture.ledger) }
            let result = try await fixture.loop.invoke(message: "列出目录")
            #expect(result.engine == "budget-paused", "fallback=\(fallback ?? "nil") must pause")
            #expect(result.reply.contains("成本预算"))
            #expect(result.reply.contains("找不到可用降级模型") || result.reply.contains("未设置 fallback_model_id"))
            #expect(result.trace.isEmpty, "pending tool must not execute")
            #expect(result.modelCalls == 1)
            #expect(fixture.mocks.primary.capturedMessages().count == 1)
            #expect(fixture.mocks.fallback.capturedMessages().isEmpty)
        }
    }

    @Test("配置编解码: on_budget_exceeded/fallback_model_id 默认 pause 且向后兼容")
    func configCodable() throws {
        let legacy = #"{"enabled":true,"budget_usd":2.0,"period":"daily","prices":{}}"#
        let decoded = try JSONDecoder().decode(CostSettings.self, from: Data(legacy.utf8))
        #expect(decoded.onBudgetExceeded == "pause")
        #expect(decoded.fallbackModelID == nil)
        let custom = CostSettings(enabled: true, budgetUSD: 1, period: "monthly", prices: [:], onBudgetExceeded: "switch", fallbackModelID: "m2")
        let data = try JSONEncoder().encode(custom)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["on_budget_exceeded"] as? String == "switch")
        #expect(object["fallback_model_id"] as? String == "m2")
        let roundtrip = try JSONDecoder().decode(CostSettings.self, from: data)
        #expect(roundtrip == custom)
    }
}
