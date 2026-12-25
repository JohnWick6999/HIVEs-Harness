import CryptoKit
import Foundation

/// OBS-1: 将运行台账导出为 OTel/OTLP JSON 或规范化 JSONL。
/// 纯离线、确定性 trace/span id;输出前对 detail/attributes 做明显凭据脱敏与截断。
public enum RunTraceExporter {
    public static let serviceName = "hiveharness"
    public static let serviceVersion = HiveHarnessCore.version
    public static let scopeName = "hiveharness.trace"

    // MARK: - IDs

    private static func hexDigest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 32-hex trace id(由 run id 确定性派生;OTLP 要求非全零)。
    public static func traceID(runID: String) -> String {
        var id = String(hexDigest("hive.trace:\(runID)").prefix(32))
        if id.allSatisfy({ $0 == "0" }) { id = String(repeating: "0", count: 31) + "1" }
        return id
    }

    /// 16-hex span id;eventSeq=nil 为 run 根 span。
    public static func spanID(runID: String, eventSeq: Int? = nil) -> String {
        let key = eventSeq.map { "hive.span:\(runID):\($0)" } ?? "hive.span:\(runID):root"
        var id = String(hexDigest(key).prefix(16))
        if id.allSatisfy({ $0 == "0" }) { id = String(repeating: "0", count: 15) + "1" }
        return id
    }

    // MARK: - OTLP primitives

    private static func nano(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 * 1_000_000_000).rounded()))
    }

    private static func clean(_ text: String, limit: Int = 2_000) -> String {
        let redacted = CapsuleRedactor.redact(text)
        return redacted.count > limit ? String(redacted.prefix(limit)) + "…" : redacted
    }

    private static func attr(_ key: String, _ value: Any) -> [String: Any] {
        if let bool = value as? Bool {
            return ["key": key, "value": ["boolValue": bool]]
        }
        if let int = value as? Int {
            return ["key": key, "value": ["intValue": String(int)]]
        }
        if let double = value as? Double {
            return ["key": key, "value": ["doubleValue": double]]
        }
        return ["key": key, "value": ["stringValue": clean(String(describing: value))]]
    }

    private static func attributes(_ values: [(String, Any)]) -> [[String: Any]] {
        values.map { attr($0.0, $0.1) }
    }

    private static func status(code: Int, message: String? = nil) -> [String: Any] {
        var object: [String: Any] = ["code": code]
        if let message, !message.isEmpty { object["message"] = clean(message, limit: 500) }
        return object
    }

    // MARK: - OTLP JSON

    private static func spanName(for event: RunEvent) -> String {
        switch event.kind {
        case .model: return "gen_ai.chat \(event.title)"
        case .tool: return "hive.tool \(event.title)"
        case .approval: return "hive.approval \(event.title)"
        case .hook: return "hive.hook \(event.title)"
        case .diagnostic: return "hive.diagnostics \(event.title)"
        case .cost: return "hive.cost \(event.title)"
        case .error: return "hive.error"
        case .context: return "hive.context"
        case .plan: return "hive.plan"
        case .question: return "hive.question"
        case .answer: return "hive.answer"
        case .started: return "hive.run.start"
        case .finished: return "hive.run.finish"
        }
    }

    private static func childAttributes(_ event: RunEvent) -> [(String, Any)] {
        var values: [(String, Any)] = [
            ("hive.event.kind", event.kind.rawValue),
            ("hive.event.title", event.title),
            ("hive.event.seq", event.seq),
        ]
        if !event.detail.isEmpty { values.append(("hive.event.detail", event.detail)) }
        for (key, value) in event.metadata.sorted(by: { $0.key < $1.key }) {
            values.append(("hive.metadata.\(key)", value))
        }
        switch event.kind {
        case .model:
            values.append(("gen_ai.operation.name", "chat"))
            values.append(("gen_ai.request.model", event.title))
            if let round = event.metadata["round"] { values.append(("hive.round", round)) }
        case .tool:
            values.append(("hive.tool.name", event.title))
            if let ok = event.ok { values.append(("hive.tool.ok", ok)) }
        case .approval:
            if let decision = event.metadata["decision"] { values.append(("hive.approval.decision", decision)) }
            if let ok = event.ok { values.append(("hive.approval.ok", ok)) }
        case .diagnostic:
            if let errors = event.metadata["errors"] { values.append(("hive.diagnostics.errors", errors)) }
            if let warnings = event.metadata["warnings"] { values.append(("hive.diagnostics.warnings", warnings)) }
        case .cost:
            if let cost = event.metadata["run_cost_usd"] { values.append(("hive.cost.usd", cost)) }
        default:
            break
        }
        return values
    }

    private static func childSpan(run: RunRecord, event: RunEvent, rootSpanID: String) -> [String: Any] {
        let start = event.timestamp
        let durationMs = max(0, event.durationMs ?? 0)
        let end = start.addingTimeInterval(Double(durationMs) / 1000.0)
        let isError = (event.ok == false) || event.kind == .error
        return [
            "traceId": traceID(runID: run.id),
            "spanId": spanID(runID: run.id, eventSeq: event.seq),
            "parentSpanId": rootSpanID,
            "name": spanName(for: event),
            "kind": 1,
            "startTimeUnixNano": nano(start),
            "endTimeUnixNano": nano(end),
            "attributes": attributes(childAttributes(event)),
            "status": status(code: isError ? 2 : 1, message: isError ? event.title : nil),
        ]
    }

    private static func rootSpan(run: RunRecord, cost: CostRecord?) -> [String: Any] {
        let end = run.finishedAt ?? run.events.last?.timestamp ?? run.startedAt
        var values: [(String, Any)] = [
            ("hive.run.id", run.id),
            ("hive.run.status", run.status.rawValue),
            ("hive.thread.id", run.threadID),
            ("hive.persona", run.persona),
            ("hive.model", run.model),
            ("gen_ai.response.model", run.model),
            ("gen_ai.usage.input_tokens", run.promptTokens),
            ("gen_ai.usage.output_tokens", run.completionTokens),
            ("hive.tokens.total", run.promptTokens + run.completionTokens),
            ("hive.event.count", run.events.count),
            ("hive.reply.preview", run.replyPreview),
        ]
        if let cost {
            values.append(("hive.cost.usd", cost.costUSD))
            values.append(("hive.cost.priced", cost.priced))
            values.append(("hive.cost.prompt_tokens", cost.promptTokens))
            values.append(("hive.cost.completion_tokens", cost.completionTokens))
            values.append(("hive.cost.cached_tokens", cost.cachedTokens))
        }
        let isError = run.status != .completed
        return [
            "traceId": traceID(runID: run.id),
            "spanId": spanID(runID: run.id),
            "name": "hive.run \(run.model)",
            "kind": 1,
            "startTimeUnixNano": nano(run.startedAt),
            "endTimeUnixNano": nano(max(end, run.startedAt)),
            "attributes": attributes(values),
            "status": status(code: isError ? 2 : 1, message: isError ? run.replyPreview : nil),
        ]
    }

    /// 生成 OTLP/HTTP JSON(可直接作为 OTLP JSON exporter payload;不联网发送)。
    public static func otlp(runs: [RunRecord], costs: [CostRecord] = []) -> [String: Any] {
        let costByRun = Dictionary(uniqueKeysWithValues: costs.map { ($0.runID, $0) })
        var allSpans: [[String: Any]] = []
        for run in runs {
            let rootID = spanID(runID: run.id)
            allSpans.append(rootSpan(run: run, cost: costByRun[run.id]))
            for event in run.events {
                if event.kind == .started || event.kind == .finished { continue }
                allSpans.append(childSpan(run: run, event: event, rootSpanID: rootID))
            }
        }
        let resource: [String: Any] = [
            "attributes": attributes([
                ("service.name", serviceName),
                ("service.version", serviceVersion),
                ("telemetry.sdk.name", "hiveharness"),
                ("telemetry.sdk.language", "swift"),
                ("hive.export.schema", "obs-1/otlp-json"),
            ]),
        ]
        return [
            "resourceSpans": [[
                "resource": resource,
                "scopeSpans": [[
                    "scope": ["name": scopeName, "version": serviceVersion],
                    "spans": allSpans,
                ]],
            ]],
        ]
    }

    /// 规范化 JSONL:第一行 run 摘要,随后每个 event 一行,方便 grep/jq/CI 归档。
    public static func jsonl(run: RunRecord, costs: [CostRecord] = []) -> String {
        var lines: [String] = []
        var header: [String: Any] = [
            "type": "run",
            "schema": "obs-1/jsonl",
            "run_id": run.id,
            "trace_id": traceID(runID: run.id),
            "span_id": spanID(runID: run.id),
            "thread_id": run.threadID,
            "persona": run.persona,
            "status": run.status.rawValue,
            "model": run.model,
            "started_at": ISO8601DateFormatter().string(from: run.startedAt),
            "prompt_tokens": run.promptTokens,
            "completion_tokens": run.completionTokens,
            "reply_preview": clean(run.replyPreview, limit: 500),
        ]
        if let end = run.finishedAt { header["finished_at"] = ISO8601DateFormatter().string(from: end) }
        if let cost = costs.first(where: { $0.runID == run.id }) {
            header["cost_usd"] = cost.costUSD
            header["cost_priced"] = cost.priced
        }
        if let data = try? JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) { lines.append(text) }
        for event in run.events {
            var object: [String: Any] = [
                "type": "event",
                "run_id": run.id,
                "seq": event.seq,
                "kind": event.kind.rawValue,
                "title": event.title,
                "detail": clean(event.detail),
                "timestamp": ISO8601DateFormatter().string(from: event.timestamp),
            ]
            if let ok = event.ok { object["ok"] = ok }
            if let duration = event.durationMs { object["duration_ms"] = duration }
            if !event.metadata.isEmpty {
                object["metadata"] = event.metadata.mapValues { clean($0, limit: 500) }
            }
            if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
               let text = String(data: data, encoding: .utf8) { lines.append(text) }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 某个 run 导出后的 span 数(1 root + 非 started/finished 事件)。
    public static func spanCount(run: RunRecord) -> Int {
        1 + run.events.filter { $0.kind != .started && $0.kind != .finished }.count
    }

    /// 便捷:OTLP JSON 字符串(pretty)。
    public static func otlpJSONString(runs: [RunRecord], costs: [CostRecord] = []) -> String? {
        guard JSONSerialization.isValidJSONObject(otlp(runs: runs, costs: costs)),
              let data = try? JSONSerialization.data(withJSONObject: otlp(runs: runs, costs: costs), options: [.prettyPrinted, .sortedKeys])
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
