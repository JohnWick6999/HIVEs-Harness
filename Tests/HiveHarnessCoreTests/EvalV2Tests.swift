import Foundation
@testable import HiveHarnessCore
import Testing

private func evalV2Dir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-evalv2-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func evalV2Run(
    id: String,
    prompt: String,
    reply: String,
    persona: String = "assistant",
    status: RunStatus = .completed,
    tools: [(String, Bool)] = [],
    startedAt: Date = Date()
) -> RunRecord {
    var events: [RunEvent] = [
        RunEvent(seq: 1, kind: .started, title: "开始", detail: prompt, timestamp: startedAt),
        RunEvent(seq: 2, kind: .model, title: "mock-model", detail: "第 1 轮", timestamp: startedAt.addingTimeInterval(0.1)),
    ]
    var seq = 3
    for (name, ok) in tools {
        events.append(RunEvent(seq: seq, kind: .tool, title: name, detail: ok ? "ok" : "err", timestamp: startedAt.addingTimeInterval(0.2), ok: ok))
        seq += 1
    }
    events.append(RunEvent(seq: seq, kind: .finished, title: "完成", detail: reply, timestamp: startedAt.addingTimeInterval(0.3)))
    return RunRecord(
        id: id, threadID: "t", persona: persona, status: status, model: "mock-model",
        startedAt: startedAt,
        finishedAt: status == .running ? nil : startedAt.addingTimeInterval(0.3),
        replyPreview: reply, promptTokens: 600, completionTokens: 400, events: events
    )
}

@Suite("N10b Eval 2.0", .serialized)
struct EvalV2Tests {
    @Test("pass@k / pass^k 数学定义与边界")
    func passMetrics() {
        #expect(abs(EvalRunner.passAtK(successes: 3, trials: 5, k: 1) - 0.6) < 0.000_001)
        #expect(abs(EvalRunner.passAtK(successes: 2, trials: 5, k: 2) - 0.7) < 0.000_001)
        #expect(abs(EvalRunner.passAtK(successes: 3, trials: 5, k: 3) - 1.0) < 0.000_001)
        #expect(EvalRunner.passAtK(successes: 0, trials: 5, k: 2) == 0)
        #expect(abs(EvalRunner.passPowerK(successes: 3, trials: 5, k: 2) - 0.36) < 0.000_001)
        #expect(EvalRunner.passPowerK(successes: 0, trials: 5, k: 2) == 0)
        #expect(EvalRunner.passPowerK(successes: 5, trials: 5, k: 3) == 1)
        #expect(EvalRunner.passAtK(successes: 0, trials: 0, k: 2) == 0)
        #expect(EvalRunner.passPowerK(successes: 0, trials: 0, k: 2) == 0)
    }

    @Test("LLM judge: JSON 解析/代码块/最低分覆盖/非法 JSON fail-closed")
    func judgeParsing() async {
        let evalCase = EvalCase(
            name: "judge", prompt: "总结项目", judgeRubric: "覆盖关键点", judgeMinScore: 0.8
        )
        let good = LLMJudge.parse(content: "```json\n{\"score\":0.9,\"passed\":true,\"reasoning\":\"好\"}\n```", evalCase: evalCase, model: "judge")
        #expect(good.error == nil)
        #expect(good.score == 0.9)
        #expect(good.passed == true)
        #expect(good.reasoning == "好")
        // score 达标覆盖 passed=false
        let override = LLMJudge.parse(content: "{\"score\":0.85,\"passed\":false,\"reasoning\":\"r\"}", evalCase: evalCase, model: "judge")
        #expect(override.passed == true)
        // score 不达标覆盖 passed=true
        let low = LLMJudge.parse(content: "{\"score\":0.5,\"passed\":true,\"reasoning\":\"r\"}", evalCase: evalCase, model: "judge")
        #expect(low.passed == false)
        let bad = LLMJudge.parse(content: "not json at all", evalCase: evalCase, model: "judge")
        #expect(bad.error != nil)
        #expect(bad.passed == nil)

        let mock = MockLLMClient(responses: [LLMResponse(content: "{\"score\":0.75,\"passed\":true,\"reasoning\":\"ok\"}")])
        let judge = LLMJudge(client: mock, model: "mock-judge")
        let result = await judge.judge(evalCase: evalCase, reply: "候选回复")
        #expect(result.error == nil)
        #expect(result.score == 0.75)
        #expect(result.passed == false, "minScore 0.8 overrides judge passed=true")
        let prompt = LLMJudge.judgePrompt(evalCase: evalCase, reply: "候选回复")
        #expect(prompt.contains("覆盖关键点"))
        #expect(prompt.contains("候选回复"))
    }

    @Test("runSuite: pass^k/case 汇总/未通过; suite report 可保存读取")
    func suitePassK() async throws {
        let dir = try evalV2Dir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let lab = EvalLab(directory: dir)
        let caseA = EvalCase(name: "A", prompt: "pa", expectations: EvalExpectations(requiredTools: [], mustContain: ["ok"]))
        let caseB = EvalCase(name: "B", prompt: "pb", expectations: EvalExpectations(requiredTools: [], mustContain: ["good"]))
        let runner = EvalRunner(lab: lab)
        let report = await runner.runSuite(cases: [caseA, caseB], k: 2, variants: ["default"]) { evalCase, _, trial in
            if evalCase.id == caseA.id {
                return evalV2Run(id: "a-\(trial)", prompt: evalCase.prompt, reply: "ok")
            }
            return evalV2Run(id: "b-\(trial)", prompt: evalCase.prompt, reply: trial == 1 ? "good" : "bad")
        }
        #expect(report.k == 2)
        #expect(report.trials.count == 4)
        #expect(report.overallSuccesses == 3)
        #expect(abs(report.overallPassRate - 0.75) < 0.000_001)
        #expect(abs(report.overallPassAtK - 1.0) < 0.000_001)
        #expect(abs(report.overallPassPowerK - 0.5625) < 0.000_001)
        let a = try #require(report.caseSummaries.first { $0.caseID == caseA.id })
        #expect(a.successes == 2)
        #expect(a.passAtK == 1)
        #expect(a.passPowerK == 1)
        let b = try #require(report.caseSummaries.first { $0.caseID == caseB.id })
        #expect(b.successes == 1)
        #expect(abs(b.passAtK - 1.0) < 0.000_001, "at least one of 2 passes")
        #expect(abs(b.passPowerK - 0.25) < 0.000_001)
        #expect(report.headToHead == nil)
        #expect(report.variants.count == 1)
        #expect(report.totalCostUSD >= 0)

        #expect(report.gateFailures(minPassRate: 0.8, minPassPowerK: nil).count == 1)
        #expect(report.gateFailures(minPassRate: 0.75, minPassPowerK: 0.56).isEmpty)
        #expect(report.gateFailures(minPassRate: nil, minPassPowerK: 0.6).count == 1)

        try lab.saveSuiteReport(report)
        let loaded = try #require(lab.latestSuiteReport())
        #expect(loaded.overallTrials == 4)
        #expect(loaded.overallSuccesses == 3)
        // 保留旧 results.json 回放兼容
        #expect(lab.latestReport() == nil)
    }

    @Test("A/B head-to-head: 逐 case 胜负 + 每 variant 门禁")
    func abHeadToHead() async throws {
        let lab = EvalLab(directory: try evalV2Dir())
        let caseA = EvalCase(name: "A", prompt: "pa", expectations: EvalExpectations(mustContain: ["ok"]))
        let caseB = EvalCase(name: "B", prompt: "pb", expectations: EvalExpectations(mustContain: ["ok"]))
        let runner = EvalRunner(lab: lab)
        let report = await runner.runSuite(cases: [caseA, caseB], k: 2, variants: ["strong", "weak"]) { evalCase, variant, trial in
            // strong: A passes both, B fails both; weak: A passes once, B passes both
            let pass: Bool
            if evalCase.id == caseA.id {
                pass = variant == "strong" ? true : trial == 0
            } else {
                pass = variant == "weak"
            }
            return evalV2Run(id: "\(variant)-\(evalCase.id)-\(trial)", prompt: evalCase.prompt, reply: pass ? "ok" : "no")
        }
        #expect(report.variants.count == 2)
        let strong = try #require(report.variants.first { $0.variant == "strong" })
        #expect(strong.trials == 4)
        #expect(strong.successes == 2)
        #expect(abs(strong.passRate - 0.5) < 0.000_001)
        let weak = try #require(report.variants.first { $0.variant == "weak" })
        #expect(weak.successes == 3)
        let h2h = try #require(report.headToHead)
        #expect(h2h.variantA == "strong")
        #expect(h2h.variantB == "weak")
        #expect(h2h.aWins == 1)
        #expect(h2h.bWins == 1)
        #expect(h2h.ties == 0)
        #expect(h2h.winner == "B", "equal case wins; higher pass rate wins")
        #expect(h2h.aPassRate == 0.5)
        #expect(h2h.bPassRate == 0.75)
        // 多 variant: 任一门禁不达标都失败
        let failures = report.gateFailures(minPassRate: 0.6, minPassPowerK: nil)
        #expect(failures.count == 1)
        #expect(failures.first?.contains("strong") == true)
    }

    @Test("judge 集成: 确定性通过但 judge 不通过/出错 → trial 失败并记录理由")
    func judgeIntegration() async throws {
        let evalCase = EvalCase(
            name: "需要评审", prompt: "总结", expectations: EvalExpectations(mustContain: ["ok"]),
            judgeRubric: "必须覆盖风险", judgeMinScore: 0.8
        )
        let judgeMock = MockLLMClient(responses: [
            LLMResponse(content: "{\"score\":0.4,\"passed\":false,\"reasoning\":\"缺少风险\"}"),
            LLMResponse(content: "not-json"),
        ])
        let judge = LLMJudge(client: judgeMock, model: "judge-model")
        let runner = EvalRunner(lab: EvalLab(directory: try evalV2Dir()))
        let low = await runner.runSuite(cases: [evalCase], k: 1, judge: judge) { evalCase, _, _ in
            evalV2Run(id: "r1", prompt: evalCase.prompt, reply: "ok 回复")
        }
        let trial = try #require(low.trials.first)
        #expect(!trial.passed)
        #expect(trial.failures.contains { $0.contains("LLM judge 未通过") })
        #expect(trial.judge?.score == 0.4)
        #expect(low.overallPassRate == 0)
        #expect(low.caseSummaries.first?.judgeMeanScore == 0.4)

        let errorReport = await runner.runSuite(cases: [evalCase], k: 1, judge: judge) { evalCase, _, _ in
            evalV2Run(id: "r2", prompt: evalCase.prompt, reply: "ok")
        }
        let errorTrial = try #require(errorReport.trials.first)
        #expect(!errorTrial.passed)
        #expect(errorTrial.failures.contains { $0.contains("LLM judge 错误") })
        #expect(errorTrial.judge?.error != nil)
    }

    @Test("executor 抛错 → trial 失败而不中断 suite")
    func executorError() async throws {
        let evalCase = EvalCase(name: "x", prompt: "p")
        let report = await EvalRunner(lab: EvalLab(directory: try evalV2Dir())).runSuite(cases: [evalCase], k: 2) { _, _, trial in
            if trial == 0 { throw HeadlessError.invalidRequest("boom") }
            return evalV2Run(id: "ok", prompt: "p", reply: "fine")
        }
        #expect(report.trials.count == 2)
        #expect(report.trials[0].passed == false)
        #expect(report.trials[0].failures.first?.contains("执行失败") == true)
        #expect(report.trials[1].passed == true)
        #expect(report.overallSuccesses == 1)
        #expect(report.variants.first?.passRate == 0.5)
    }

    @Test("失败→回归: captureFailure 生成应完成 case; 成功运行仍走 capture; 去重")
    func captureFailureRegression() throws {
        let lab = EvalLab(directory: try evalV2Dir())
        let failed = evalV2Run(id: "fail-1", prompt: "修复构建", reply: "失败", status: .failed)
        let captured = try lab.captureFailure(run: failed)
        #expect(captured.name.hasPrefix("回归:"))
        #expect(captured.prompt == "修复构建")
        #expect(captured.sourceRunID == "fail-1")
        #expect(captured.expectations.requireCompleted)
        #expect(captured.expectations.requiredTools.isEmpty)
        #expect(captured.expectations.maxToolErrors == nil)
        #expect(try lab.loadCases().count == 1)
        // 同一失败运行去重
        _ = try lab.captureFailure(run: failed)
        #expect(try lab.loadCases().count == 1)
        // 成功运行不能 captureFailure,但可以 capture
        let done = evalV2Run(id: "ok-1", prompt: "修复构建", reply: "成功")
        #expect(throws: EvalLabError.self) { _ = try lab.captureFailure(run: done) }
        _ = try lab.capture(run: done, name: "成功样本")
        #expect(try lab.loadCases().count == 2)
    }
}
