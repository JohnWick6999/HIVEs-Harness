import Foundation
@testable import HiveHarnessCore
import Testing

private func obsRun(
    id: String = "run-trace-1",
    status: RunStatus = .completed,
    reply: String = "done",
    withSecret: Bool = false
) -> RunRecord {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let detail = withSecret ? "tool output sk-example-0000000000000000 finished" : "tool output"
    let events: [RunEvent] = [
        RunEvent(seq: 1, kind: .started, title: "开始", detail: "prompt", timestamp: start),
        RunEvent(seq: 2, kind: .model, title: "gpt-4o-mini", detail: "第 1 轮", timestamp: start.addingTimeInterval(0.2), durationMs: 120, metadata: ["round": "1"]),
        RunEvent(seq: 3, kind: .tool, title: "write_file", detail: detail, timestamp: start.addingTimeInterval(0.4), durationMs: 30, ok: true, metadata: ["path": "note.txt"]),
        RunEvent(seq: 4, kind: .approval, title: "shell", detail: "审批", timestamp: start.addingTimeInterval(0.5), ok: false, metadata: ["decision": "reject"]),
        RunEvent(seq: 5, kind: .tool, title: "run_command", detail: "failed", timestamp: start.addingTimeInterval(0.6), ok: false, metadata: ["command": "echo x"]),
        RunEvent(seq: 6, kind: .diagnostic, title: "自动诊断", detail: "1 errors", timestamp: start.addingTimeInterval(0.7), durationMs: 50, ok: false, metadata: ["errors": "1", "warnings": "0"]),
        RunEvent(seq: 7, kind: .cost, title: "模型成本", detail: "约 $0.001", timestamp: start.addingTimeInterval(0.8), metadata: ["run_cost_usd": "0.001"]),
        RunEvent(seq: 8, kind: .error, title: "错误", detail: "boom sk-example-0000000000000000", timestamp: start.addingTimeInterval(0.9), ok: false),
        RunEvent(seq: 9, kind: .finished, title: "完成", detail: reply, timestamp: start.addingTimeInterval(1.0)),
    ]
    return RunRecord(
        id: id, threadID: "thread-1", persona: "assistant", status: status,
        model: "gpt-4o-mini", startedAt: start, finishedAt: start.addingTimeInterval(1.0),
        replyPreview: withSecret ? "reply sk-example-0000000000000000" : reply,
        promptTokens: 600, completionTokens: 400, events: events
    )
}

private func obsCost(runID: String = "run-trace-1", cost: Double = 0.0123) -> CostRecord {
    CostRecord(
        runID: runID, threadID: "thread-1", persona: "assistant", model: "gpt-4o-mini",
        engine: "tool-loop", promptTokens: 600, completionTokens: 400, cachedTokens: 0,
        costUSD: cost, priced: true, recordedAt: Date(timeIntervalSince1970: 1_800_000_001)
    )
}

private func attrValue(_ span: [String: Any], key: String) -> Any? {
    guard let attrs = span["attributes"] as? [[String: Any]] else { return nil }
    guard let entry = attrs.first(where: { ($0["key"] as? String) == key }),
          let value = entry["value"] as? [String: Any] else { return nil }
    if let s = value["stringValue"] as? String { return s }
    if let s = value["intValue"] as? String { return s }
    if let s = value["intValue"] as? Int { return String(s) }
    if let d = value["doubleValue"] as? Double { return d }
    if let b = value["boolValue"] as? Bool { return b }
    return nil
}

private func allSpans(_ otlp: [String: Any]) -> [[String: Any]] {
    guard let resourceSpans = otlp["resourceSpans"] as? [[String: Any]],
          let first = resourceSpans.first,
          let scopeSpans = first["scopeSpans"] as? [[String: Any]],
          let firstScope = scopeSpans.first
    else { return [] }
    return firstScope["spans"] as? [[String: Any]] ?? []
}

@Suite("OBS-1 可观测性 trace 导出与成本门禁")
struct ObservabilityTests {
    @Test("OTLP: 确定性 trace/span ID、父子关系、gen_ai/tool/approval/cost 属性、状态")
    func otlpStructure() throws {
        let run = obsRun()
        let cost = obsCost()
        let otlp = RunTraceExporter.otlp(runs: [run], costs: [cost])
        let resourceSpans = try #require(otlp["resourceSpans"] as? [[String: Any]])
        #expect(resourceSpans.count == 1)
        let resource = try #require(resourceSpans[0]["resource"] as? [String: Any])
        let resourceAttrs = try #require(resource["attributes"] as? [[String: Any]])
        let service = resourceAttrs.first { ($0["key"] as? String) == "service.name" }
        #expect(((service?["value"] as? [String: Any])?["stringValue"] as? String) == "hiveharness")

        let spans = allSpans(otlp)
        // 9 events - 2 skipped(started/finished) + 1 root = 8
        #expect(spans.count == 8)
        let root = try #require(spans.first { ($0["name"] as? String)?.hasPrefix("hive.run ") == true })
        let traceID = try #require(root["traceId"] as? String)
        let rootID = try #require(root["spanId"] as? String)
        #expect(traceID.count == 32)
        #expect(traceID.allSatisfy { $0.isHexDigit })
        #expect(rootID.count == 16)
        #expect(root["parentSpanId"] == nil)
        #expect(traceID == RunTraceExporter.traceID(runID: run.id), "deterministic")
        #expect(rootID == RunTraceExporter.spanID(runID: run.id))
        #expect(traceID == RunTraceExporter.traceID(runID: run.id))
        #expect((root["status"] as? [String: Any])?["code"] as? Int == 1)
        #expect(attrValue(root, key: "hive.run.id") as? String == run.id)
        #expect(attrValue(root, key: "hive.run.status") as? String == "completed")
        #expect(attrValue(root, key: "hive.thread.id") as? String == "thread-1")
        #expect(attrValue(root, key: "gen_ai.response.model") as? String == "gpt-4o-mini")
        #expect(attrValue(root, key: "gen_ai.usage.input_tokens") as? String == "600")
        #expect(attrValue(root, key: "gen_ai.usage.output_tokens") as? String == "400")
        #expect((attrValue(root, key: "hive.cost.usd") as? Double) == 0.0123)
        #expect(attrValue(root, key: "hive.cost.priced") as? Bool == true)

        let children = spans.filter { ($0["parentSpanId"] as? String) == rootID }
        #expect(children.count == 7)
        #expect(children.allSatisfy { ($0["traceId"] as? String) == traceID })
        #expect(children.allSatisfy { ($0["spanId"] as? String)?.count == 16 })
        #expect(Set(children.compactMap { $0["spanId"] as? String }).count == 7, "unique span ids")

        let model = try #require(children.first { ($0["name"] as? String) == "gen_ai.chat gpt-4o-mini" })
        #expect(attrValue(model, key: "gen_ai.operation.name") as? String == "chat")
        #expect(attrValue(model, key: "gen_ai.request.model") as? String == "gpt-4o-mini")
        #expect(attrValue(model, key: "hive.round") as? String == "1")
        #expect(model["status"] is [String: Any])

        let toolOk = try #require(children.first { ($0["name"] as? String) == "hive.tool write_file" })
        #expect(attrValue(toolOk, key: "hive.tool.ok") as? Bool == true)
        #expect((toolOk["status"] as? [String: Any])?["code"] as? Int == 1)
        let toolFail = try #require(children.first { ($0["name"] as? String) == "hive.tool run_command" })
        #expect((toolFail["status"] as? [String: Any])?["code"] as? Int == 2)
        let approval = try #require(children.first { ($0["name"] as? String) == "hive.approval shell" })
        #expect(attrValue(approval, key: "hive.approval.decision") as? String == "reject")
        #expect((approval["status"] as? [String: Any])?["code"] as? Int == 2)
        let diag = try #require(children.first { ($0["name"] as? String)?.hasPrefix("hive.diagnostics") == true })
        #expect(attrValue(diag, key: "hive.diagnostics.errors") as? String == "1")
        let costSpan = try #require(children.first { ($0["name"] as? String) == "hive.cost 模型成本" })
        #expect(attrValue(costSpan, key: "hive.cost.usd") as? String == "0.001")

        // 失败的 run → root status ERROR;成功 run → OK
        let failed = obsRun(id: "run-fail", status: .failed, reply: "bad")
        let failedRoot = try #require(allSpans(RunTraceExporter.otlp(runs: [failed])).first)
        #expect((failedRoot["status"] as? [String: Any])?["code"] as? Int == 2)
        #expect(RunTraceExporter.traceID(runID: "run-fail") != traceID)
    }

    @Test("Trace 脱敏/截断: 明显凭据不出现; JSONL 行数与字段")
    func redactionAndJSONL() throws {
        let run = obsRun(withSecret: true)
        let otlp = RunTraceExporter.otlp(runs: [run], costs: [obsCost()])
        let serialized = try JSONSerialization.data(withJSONObject: otlp, options: [.sortedKeys])
        let text = String(data: serialized, encoding: .utf8) ?? ""
        #expect(!text.contains("sk-example-0000000000000000"))
        #expect(text.contains("[REDACTED]"))

        let jsonl = RunTraceExporter.jsonl(run: run, costs: [obsCost()])
        let lines = jsonl.split(separator: "\n").map(String.init)
        #expect(lines.count == 1 + run.events.count)
        let header = try #require(try JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
        #expect(header["type"] as? String == "run")
        #expect(header["run_id"] as? String == run.id)
        #expect(header["trace_id"] as? String == RunTraceExporter.traceID(runID: run.id))
        #expect(header["status"] as? String == "completed")
        #expect((header["cost_usd"] as? Double) == 0.0123)
        #expect(!(header["reply_preview"] as? String ?? "").contains("sk-example-0000000000000000"))
        let event = try #require(try JSONSerialization.jsonObject(with: Data(lines[2].utf8)) as? [String: Any])
        #expect(event["type"] as? String == "event")
        #expect(event["kind"] as? String == "model")
        #expect(event["title"] as? String == "gpt-4o-mini")
        #expect(!jsonl.contains("sk-example-0000000000000000"))
    }

    @Test("CostGate: 周期花费/单次最高/未定价阈值; 空记录与无阈值通过")
    func costGate() {
        let records = [
            CostRecord(runID: "r1", threadID: "t", persona: "p", model: "m", engine: "e", promptTokens: 1, completionTokens: 1, cachedTokens: 0, costUSD: 0.6, priced: true, recordedAt: Date()),
            CostRecord(runID: "r2", threadID: "t", persona: "p", model: "unknown", engine: "e", promptTokens: 1, completionTokens: 1, cachedTokens: 0, costUSD: 0, priced: false, recordedAt: Date()),
            CostRecord(runID: "r3", threadID: "t", persona: "p", model: "m", engine: "e", promptTokens: 1, completionTokens: 1, cachedTokens: 0, costUSD: 0.5, priced: true, recordedAt: Date()),
        ]
        let pass = CostGate.evaluate(records: records, policy: CostGatePolicy(maxSpentUSD: 1.1, maxSingleRunUSD: 0.6, maxUnpricedRuns: 1))
        #expect(pass.passed)
        #expect(pass.failures.isEmpty)
        #expect(pass.checkedRuns == 3)
        #expect(abs(pass.spentUSD - 1.1) < 0.000_001)
        #expect(pass.maxSingleRunUSD == 0.6)
        #expect(pass.unpricedRuns == 1)

        let fail = CostGate.evaluate(records: records, policy: CostGatePolicy(maxSpentUSD: 1.0, maxSingleRunUSD: 0.55, maxUnpricedRuns: 0))
        #expect(!fail.passed)
        #expect(fail.failures.count == 3)
        #expect(fail.failures.contains { $0.contains("周期花费") })
        #expect(fail.failures.contains { $0.contains("单次运行") })
        #expect(fail.failures.contains { $0.contains("未定价") })

        // 边界:恰好等于阈值通过
        let boundary = CostGate.evaluate(records: records, policy: CostGatePolicy(maxSpentUSD: 1.1, maxSingleRunUSD: 0.6, maxUnpricedRuns: 1))
        #expect(boundary.passed)
        // 无阈值/空记录
        #expect(CostGate.evaluate(records: records, policy: CostGatePolicy()).passed)
        #expect(CostGate.evaluate(records: [], policy: CostGatePolicy(maxSpentUSD: 0)).passed)
        #expect(CostGate.evaluate(records: [], policy: CostGatePolicy(maxUnpricedRuns: 0)).passed)
    }

    @Test("CLI trace/cost smoke 的纯数据准备: OTLP 可写文件、JSON 序列化")
    func otlpFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hive-obs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = try #require(RunTraceExporter.otlpJSONString(runs: [obsRun()], costs: [obsCost()]))
        let file = dir.appendingPathComponent("trace.json")
        try text.write(to: file, atomically: true, encoding: .utf8)
        let loaded = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(loaded != nil)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("resourceSpans"))
    }
}
