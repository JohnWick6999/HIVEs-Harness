import Foundation
@testable import HiveHarnessCore
import Testing

private func costUTC() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func costDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    costUTC().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func costTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-cost-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func usage(_ prompt: Int, _ completion: Int = 0, cached: Int = 0) -> LLMUsage {
    LLMUsage(promptTokens: prompt, completionTokens: completion, cachedTokens: cached)
}

@Suite("N10a 成本 Governor", .serialized)
struct CostGovernorTests {
    @Test("价格表: 内置/覆盖/最长匹配/缓存价/未知模型/本地模型")
    func pricing() {
        let table = PriceTable(overrides: [
            "my-model": ModelPrice(inputPerMillion: 2, outputPerMillion: 4, cachedInputPerMillion: 0.5),
        ])
        let deepseek = try! #require(table.price(for: "deepseek-chat"))
        #expect(deepseek.inputPerMillion == 0.27)
        #expect(deepseek.outputPerMillion == 1.10)
        #expect(table.price(for: "deepseek-chat-2026")?.inputPerMillion == 0.27)
        #expect(table.price(for: "my-model-v2")?.outputPerMillion == 4)
        #expect(table.price(for: "unknown-future-model") == nil)
        #expect(table.price(for: "ollama:flint")?.inputPerMillion == 0)

        let governor = CostGovernor(configuration: CostSettings(), ledgerDirectory: try! costTempDirectory())
        // 1M input + 1M output = 0.27 + 1.10
        let plain = governor.costUSD(model: "deepseek-chat", usage: usage(1_000_000, 1_000_000))
        #expect(abs(plain - 1.37) < 0.000_001)
        // 800k uncached * 0.27 + 200k cached * 0.07 + 1M output * 1.10
        let cached = governor.costUSD(model: "deepseek-chat", usage: usage(1_000_000, 1_000_000, cached: 200_000))
        #expect(abs(cached - 1.33) < 0.000_001)
        #expect(governor.costUSD(model: "unknown-model", usage: usage(1_000_000)) == 0)
        #expect(governor.costUSD(model: "ollama:flint", usage: usage(1_000_000, 1_000_000)) == 0)
        var priced: Bool? = nil
        _ = governor.costUSD(model: "unknown-model", usage: usage(100), priced: &priced)
        #expect(priced == false)
        _ = governor.costUSD(model: "deepseek-chat", usage: usage(100), priced: &priced)
        #expect(priced == true)
    }

    @Test("账本/周期报表: daily/monthly/total、按模型汇总、未定价、剩余预算")
    func ledgerAndReport() throws {
        let dir = try costTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let day1 = costDate(2026, 12, 26, 10)
        let day1b = costDate(2026, 12, 26, 11)
        let day2 = costDate(2026, 12, 27, 9)
        let config = CostSettings(
            enabled: true, budgetUSD: 5, period: "daily",
            prices: [
                "gpt-4o": ModelPrice(inputPerMillion: 2.5, outputPerMillion: 10),
                "deepseek-chat": ModelPrice(inputPerMillion: 0.27, outputPerMillion: 1.10),
            ]
        )
        let governor = CostGovernor(configuration: config, ledgerDirectory: dir, calendar: costUTC())
        try governor.ledger.append(CostRecord(runID: "r1", threadID: "t", persona: "p", model: "deepseek-chat", engine: "tool-loop", promptTokens: 1_000_000, completionTokens: 0, cachedTokens: 0, costUSD: 0.27, priced: true, recordedAt: day1))
        try governor.ledger.append(CostRecord(runID: "r2", threadID: "t", persona: "p", model: "gpt-4o", engine: "tool-loop", promptTokens: 0, completionTokens: 1_000_000, cachedTokens: 0, costUSD: 10.0, priced: true, recordedAt: day1b))
        try governor.ledger.append(CostRecord(runID: "r3", threadID: "t", persona: "p", model: "unknown-model", engine: "tool-loop", promptTokens: 1_000_000, completionTokens: 0, cachedTokens: 0, costUSD: 0, priced: false, recordedAt: day1b))
        try governor.ledger.append(CostRecord(runID: "r4", threadID: "t", persona: "p", model: "deepseek-chat", engine: "tool-loop", promptTokens: 0, completionTokens: 1_000_000, cachedTokens: 0, costUSD: 1.10, priced: true, recordedAt: day2))
        let day1Report = governor.report(now: costDate(2026, 12, 26, 12))
        #expect(day1Report.period == "daily")
        #expect(day1Report.runCount == 3)
        #expect(day1Report.pricedRunCount == 2)
        #expect(day1Report.unpricedRunCount == 1)
        #expect(abs(day1Report.spentUSD - 10.27) < 0.0001)
        #expect(day1Report.budgetUSD == 5)
        #expect(day1Report.isOverBudget)
        #expect(day1Report.remainingUSD == 0)
        #expect(day1Report.byModel.first { $0.model == "gpt-4o" }?.costUSD == 10.0)
        #expect(day1Report.byModel.first { $0.model == "unknown-model" }?.unpricedRuns == 1)
        #expect(day1Report.recent.count == 3)

        let day2Report = governor.report(now: costDate(2026, 12, 27, 12))
        #expect(day2Report.runCount == 1)
        #expect(abs(day2Report.spentUSD - 1.10) < 0.0001)
        #expect(day2Report.remainingUSD != nil)
        #expect(abs((day2Report.remainingUSD ?? 0) - 3.9) < 0.0001)

        let monthly = CostGovernor(
            configuration: CostSettings(enabled: true, budgetUSD: 0, period: "monthly"),
            ledgerDirectory: dir, calendar: costUTC()
        ).report(now: costDate(2026, 12, 27, 12))
        #expect(monthly.runCount == 4)
        #expect(abs(monthly.spentUSD - 11.37) < 0.0001)
        #expect(monthly.remainingUSD == nil)

        let total = CostGovernor(
            configuration: CostSettings(enabled: true, budgetUSD: 0, period: "total"),
            ledgerDirectory: dir, calendar: costUTC()
        ).report(now: costDate(2027, 1, 1, 0))
        #expect(total.runCount == 4)
        #expect(total.since == nil)
    }

    @Test("运行前预算门禁: 已用尽则拒绝新运行且不调用模型")
    func preRunGate() async throws {
        let ledgerDir = try costTempDirectory()
        defer { try? FileManager.default.removeItem(at: ledgerDir) }
        let governor = CostGovernor(
            configuration: CostSettings(enabled: true, budgetUSD: 0.2, period: "daily"),
            ledgerDirectory: ledgerDir
        )
        _ = try governor.record(
            runID: "old", threadID: "t", persona: "p", model: "deepseek-chat", engine: "tool-loop",
            usage: usage(1_000_000), at: Date()
        )
        var config = AppConfig.default
        config.cost.enabled = true
        config.cost.budgetUSD = 0.2
        config.cost.period = "daily"
        let fixture = try makeAgentFixture(
            responses: [LLMResponse(content: "should not be called")],
            config: config,
            costLedgerDirectory: ledgerDir
        )
        await #expect(throws: CostGovernorError.self) {
            _ = try await fixture.loop.invoke(message: "你好")
        }
        #expect(fixture.mock.capturedMessages().isEmpty)
        #expect(governor.remainingBudget() == 0)
        #expect(governor.report().isOverBudget)
    }

    @Test("运行中达到预算: 下一次模型调用前暂停, 不执行本轮待执行工具; 写入账本与 cost 事件")
    func midRunPause() async throws {
        let ledgerDir = try costTempDirectory()
        defer { try? FileManager.default.removeItem(at: ledgerDir) }
        var config = AppConfig.default
        config.cost.enabled = true
        config.cost.budgetUSD = 0.5
        config.cost.period = "daily"
        config.cost.prices = ["gpt-4o-mini": ModelPrice(inputPerMillion: 1.0, outputPerMillion: 0)]
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(
                    content: "",
                    toolCalls: [ToolCall(name: "list_dir", arguments: #"{"path":"."}"#)],
                    usage: usage(1_000_000)
                ),
                LLMResponse(content: "不应被调用"),
            ],
            config: config,
            costLedgerDirectory: ledgerDir
        )
        let result = try await fixture.loop.invoke(message: "列出目录")
        #expect(result.engine == "budget-paused")
        #expect(result.reply.contains("成本预算"))
        #expect(result.trace.isEmpty, "pending tool must not execute when budget reached")
        #expect(result.modelCalls == 1)
        #expect(fixture.mock.capturedMessages().count == 1, "no second model call after budget reached")
        #expect(result.usage.promptTokens == 1_000_000)

        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        #expect(events.contains { $0.kind == .cost && $0.title == "成本预算暂停" && $0.ok == false })
        #expect(events.contains { $0.kind == .cost && $0.title == "模型成本" })
        let governor = CostGovernor(configuration: config.cost, ledgerDirectory: ledgerDir)
        let report = governor.report()
        #expect(report.runCount == 1)
        #expect(abs(report.spentUSD - 1.0) < 0.0001)
        #expect(report.unpricedRunCount == 0)
        #expect(governor.remainingBudget() == 0)
    }

    @Test("未设上限/关闭预算时正常完成并按启用状态记账")
    func unlimitedAndDisabled() async throws {
        let ledgerDir = try costTempDirectory()
        defer { try? FileManager.default.removeItem(at: ledgerDir) }
        var config = AppConfig.default
        config.cost.enabled = true
        config.cost.budgetUSD = 0
        config.cost.period = "total"
        config.cost.prices = ["gpt-4o-mini": ModelPrice(inputPerMillion: 1.0, outputPerMillion: 1.0)]
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "ok", usage: usage(1_000_000, 1_000_000)),
            ],
            config: config,
            costLedgerDirectory: ledgerDir
        )
        let result = try await fixture.loop.invoke(message: "你好")
        #expect(result.reply == "ok")
        #expect(result.engine != "budget-paused")
        let governor = CostGovernor(configuration: config.cost, ledgerDirectory: ledgerDir)
        #expect(governor.ledger.loadRecords().count == 1)
        #expect(abs(governor.report().spentUSD - 2.0) < 0.0001)

        // disabled: no ledger writes
        var off = AppConfig.default
        off.cost.enabled = false
        let offDir = try costTempDirectory()
        defer { try? FileManager.default.removeItem(at: offDir) }
        let offFixture = try makeAgentFixture(
            responses: [LLMResponse(content: "ok", usage: usage(1_000_000))],
            config: off,
            costLedgerDirectory: offDir
        )
        _ = try await offFixture.loop.invoke(message: "你好")
        #expect(CostLedger(directory: offDir).loadRecords().isEmpty)
        #expect(CostGovernor(configuration: off.cost, ledgerDirectory: offDir).remainingBudget() == nil)
    }

    @Test("旧配置缺失 cost 时默认关闭/无上限")
    func legacyDefaults() throws {
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(decoded.cost.enabled == false)
        #expect(decoded.cost.budgetUSD == 0)
        #expect(decoded.cost.period == "daily")
        #expect(decoded.cost.prices.isEmpty)
    }
}
