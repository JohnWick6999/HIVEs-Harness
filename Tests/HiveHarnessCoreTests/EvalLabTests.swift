import Foundation
@testable import HiveHarnessCore
import Testing

private func evalTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-eval-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func evalRun(
    id: String = "run-1",
    prompt: String = "检查项目",
    persona: String = "assistant",
    status: RunStatus = .completed,
    tools: [(String, Bool)] = [("list_dir", true), ("grep", true)],
    approvalRejects: Int = 0,
    tokens: Int = 100,
    reply: String = "完成检查",
    startedAt: Date = Date(timeIntervalSince1970: 1_800_000_000)
) -> RunRecord {
    var events: [RunEvent] = [
        RunEvent(seq: 1, kind: .started, title: "开始", detail: prompt, timestamp: startedAt),
        RunEvent(seq: 2, kind: .model, title: "model", detail: "第 1 轮", timestamp: startedAt.addingTimeInterval(0.2)),
    ]
    var seq = 3
    for (name, ok) in tools {
        events.append(RunEvent(seq: seq, kind: .tool, title: name, detail: "ok", timestamp: startedAt.addingTimeInterval(0.3), ok: ok))
        seq += 1
    }
    for _ in 0..<approvalRejects {
        events.append(RunEvent(seq: seq, kind: .approval, title: "shell", detail: "拒绝", timestamp: startedAt.addingTimeInterval(0.4), ok: false))
        seq += 1
    }
    events.append(RunEvent(seq: seq, kind: .finished, title: "完成", detail: reply, timestamp: startedAt.addingTimeInterval(0.5)))
    return RunRecord(
        id: id,
        threadID: "t",
        persona: persona,
        status: status,
        model: "mock",
        startedAt: startedAt,
        finishedAt: status == .running ? nil : startedAt.addingTimeInterval(0.5),
        replyPreview: reply,
        promptTokens: tokens / 2,
        completionTokens: tokens - tokens / 2,
        events: events
    )
}

@Suite("私有回放评测 Lab")
struct EvalLabTests {
    @Test("从成功运行捕获 golden case 并评测通过")
    func captureAndPass() throws {
        let dir = try evalTempDir()
        let lab = EvalLab(directory: dir)
        let run = evalRun()
        let captured = try lab.capture(run: run, name: "检查项目回归")
        #expect(captured.name == "检查项目回归")
        #expect(captured.prompt == "检查项目")
        #expect(captured.sourceRunID == "run-1")
        #expect(captured.expectations.requiredTools == ["list_dir", "grep"])
        #expect(captured.expectations.maxToolErrors == 0)

        let result = EvalLab.evaluate(evalCase: captured, run: run)
        #expect(result.passed)
        #expect(result.failures.isEmpty)
        #expect(result.metrics?.toolErrors == 0)
        #expect(result.metrics?.totalTokens == 100)
        #expect(result.metrics?.durationMs == 500)

        // 重新捕获同一运行不会重复创建 case。
        _ = try lab.capture(run: run)
        #expect(try lab.loadCases().count == 1)
        #expect(try lab.loadCases().first?.id == captured.id)
    }

    @Test("状态/工具/错误/审批/token/回复约束均能判定失败")
    func failures() throws {
        let captured = EvalCase(
            name: "严格 case",
            prompt: "检查项目",
            expectations: EvalExpectations(
                requireCompleted: true,
                requiredTools: ["list_dir", "grep"],
                forbiddenTools: ["shell"],
                maxToolErrors: 0,
                maxApprovalRejects: 0,
                maxTotalTokens: 80,
                mustContain: ["完成"],
                mustNotContain: ["危险"]
            )
        )
        let run = evalRun(
            status: .failed,
            tools: [("list_dir", true), ("shell", false)],
            approvalRejects: 1,
            tokens: 100,
            reply: "危险 失败"
        )
        let result = EvalLab.evaluate(evalCase: captured, run: run)
        #expect(!result.passed)
        #expect(result.failures.contains { $0.contains("运行状态") })
        #expect(result.failures.contains { $0.contains("缺少必需工具: grep") })
        #expect(result.failures.contains { $0.contains("禁止工具: shell") })
        #expect(result.failures.contains { $0.contains("工具错误") })
        #expect(result.failures.contains { $0.contains("审批拒绝") })
        #expect(result.failures.contains { $0.contains("token") })
        #expect(result.failures.contains { $0.contains("缺少预期文本: 完成") })
        #expect(result.failures.contains { $0.contains("禁止文本: 危险") })
    }

    @Test("report 按 prompt+persona 选择最新运行,缺失 case 标记 missing")
    func reportLatestRunAndMissing() throws {
        let dir = try evalTempDir()
        let lab = EvalLab(directory: dir)
        let old = evalRun(id: "old", status: .failed, reply: "旧失败", startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let new = evalRun(id: "new", status: .completed, reply: "新成功", startedAt: Date(timeIntervalSince1970: 1_800_100_000))
        _ = try lab.capture(run: new, name: "检查项目回归")
        let missing = EvalCase(name: "缺失", prompt: "没有运行", persona: "assistant")
        var cases = try lab.loadCases()
        cases.append(missing)
        try lab.saveCases(cases)

        let report = try lab.evaluate(runs: [old, new])
        #expect(report.caseCount == 2)
        #expect(report.passedCount == 1)
        #expect(report.missingCount == 1)
        #expect(report.results.first { $0.caseName == "检查项目回归" }?.runID == "new")
        #expect(report.results.first { $0.caseName == "缺失" }?.runID == nil)
        #expect(lab.latestReport()?.summary == report.summary)
    }

    @Test("失败运行不能作为 golden case")
    func captureRejectsFailedRun() throws {
        let lab = EvalLab(directory: try evalTempDir())
        #expect(throws: EvalLabError.self) {
            _ = try lab.capture(run: evalRun(status: .failed))
        }
    }
}
