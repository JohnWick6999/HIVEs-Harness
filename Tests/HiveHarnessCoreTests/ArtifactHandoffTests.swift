import Foundation
@testable import HiveHarnessCore
import Testing

private func artifactTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-artifact-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Suite("N11a 产物台账与 Handoff Capsule", .serialized)
struct ArtifactHandoffTests {
    @Test("产物台账: hash/kind/版本递增/blob/列表/恢复/保留期清理")
    func ledgerLifecycle() throws {
        let root = try artifactTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = root.appendingPathComponent("ws", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let file = workspace.appendingPathComponent("report.md")
        try "hello v1".write(to: file, atomically: true, encoding: .utf8)
        let ledgerDir = root.appendingPathComponent("artifacts", isDirectory: true)
        let ledger = ArtifactLedger(directory: ledgerDir, retentionDays: 30)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let r1 = try ledger.record(fileURL: file, runID: "run-1", threadID: "t1", persona: "assistant", tool: "write_file", workspace: workspace, now: now)
        #expect(r1.version == 1)
        #expect(r1.kind == "text")
        #expect(r1.name == "report.md")
        #expect(r1.workspaceRelativePath == "report.md")
        #expect(r1.size == 8)
        #expect(r1.sha256 == ArtifactLedger.sha256(Data("hello v1".utf8)))
        #expect(r1.blob == r1.sha256)
        #expect(r1.runID == "run-1")
        #expect(r1.tool == "write_file")
        #expect(r1.expiresAt != nil)
        let blob1 = ledgerDir.appendingPathComponent("blobs/\(r1.sha256)")
        #expect(FileManager.default.fileExists(atPath: blob1.path))

        try "hello v2 changed".write(to: file, atomically: true, encoding: .utf8)
        let r2 = try ledger.record(fileURL: file, runID: "run-2", threadID: "t1", persona: "assistant", tool: "edit_file", workspace: workspace, now: now.addingTimeInterval(3600))
        #expect(r2.version == 2)
        #expect(r2.sha256 != r1.sha256)
        #expect(ledger.versions(of: file.path).map(\.version) == [1, 2])
        #expect(ledger.list(threadID: "t1").count == 2)
        #expect(ledger.list(threadID: "other").isEmpty)
        #expect(ledger.list(limit: 1).count == 1)

        // 恢复旧版本到任意位置(不覆盖原文件)
        let restored = root.appendingPathComponent("restored.md")
        _ = try ledger.restore(recordID: r1.id, to: restored)
        #expect(try String(contentsOf: restored, encoding: .utf8) == "hello v1")
        #expect(try String(contentsOf: file, encoding: .utf8) == "hello v2 changed")

        // 缺失文件/记录错误
        #expect(throws: ArtifactLedgerError.self) {
            _ = try ledger.record(fileURL: root.appendingPathComponent("nope.txt"))
        }
        #expect(throws: ArtifactLedgerError.self) {
            _ = try ledger.restore(recordID: "missing")
        }

        // 保留期清理:未到期保留;到期后记录+无引用 blob 删除
        let before = ledger.prune(now: now.addingTimeInterval(10 * 86400))
        #expect(before.removedRecords == 0)
        #expect(ledger.loadRecords().count == 2)
        let after = ledger.prune(now: now.addingTimeInterval(40 * 86400))
        #expect(after.removedRecords == 2)
        #expect(after.removedBlobs == 2)
        #expect(ledger.loadRecords().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: blob1.path))
    }

    @Test("AgentLoop 集成: 工具写文件后自动记入产物台账(runID/thread/tool/hash)")
    func agentLoopArtifacts() async throws {
        let ledgerDir = try artifactTempDir()
        defer { try? FileManager.default.removeItem(at: ledgerDir) }
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"note.txt","content":"artifact ledger body"}"#)]),
                LLMResponse(content: "完成"),
            ],
            artifactLedgerDirectory: ledgerDir
        )
        defer { try? FileManager.default.removeItem(at: fixture.workspace.deletingLastPathComponent()) }
        // 清理 fixture 自己的临时父目录(仅尽力)
        let result = try await fixture.loop.invoke(message: "写文件", threadID: "artifact-thread")
        #expect(result.reply == "完成")
        let records = ArtifactLedger(directory: ledgerDir).list(threadID: "artifact-thread")
        let record = try #require(records.first)
        #expect(record.name == "note.txt")
        #expect(record.tool == "write_file")
        #expect(record.version == 1)
        #expect(record.runID != nil)
        #expect(record.sha256 == ArtifactLedger.sha256(Data("artifact ledger body".utf8)))
        #expect(record.workspaceRelativePath == "note.txt")
        #expect(FileManager.default.fileExists(atPath: ledgerDir.appendingPathComponent("blobs/\(record.sha256)").path))
    }

    @Test("DSH/HIVE Capsule: 解析/渲染往返、控制面、continuation prompt、脱敏")
    func capsuleParseRenderRoundTrip() throws {
        let sample = """
        # Task handoff capsule

        - source session: session-abc
        - workspace: /tmp/ws
        - generated: 2026-12-26T02:00:00.000Z
        - visible events: 12 / log events: 34

        ## Task control plane

        ### Goal

        完成 N11

        ### Plan

        - 步骤一
        - 步骤二

        ### Decisions

        - 使用 DSH 兼容格式

        ### Artifacts

        - /tmp/ws/report.md (sha256:abc123)

        ## Recent task conversation

        ### USER

        继续开发

        ### ASSISTANT

        已完成部分; token sk-example-0000000000000000 不应泄漏。

        ### USER [prior handoff capsule]

        上一轮交接

        ## Recent tools invoked

        - write_file
        - read_file

        ## Continuation contract

        - This is a continuation of the source session, not a new task.
        """
        let capsule = try HandoffCapsule.parse(sample)
        #expect(capsule.sourceSession == "session-abc")
        #expect(capsule.workspace == "/tmp/ws")
        #expect(capsule.visibleEvents == 12)
        #expect(capsule.logEvents == 34)
        #expect(capsule.goal == "完成 N11")
        #expect(capsule.plan == ["步骤一", "步骤二"])
        #expect(capsule.decisions == ["使用 DSH 兼容格式"])
        #expect(capsule.artifacts == ["/tmp/ws/report.md (sha256:abc123)"])
        #expect(capsule.messages.count == 3)
        #expect(capsule.messages[0].role == "user")
        #expect(capsule.messages[1].role == "assistant")
        #expect(capsule.messages[2].isContinuation == true)
        #expect(capsule.recentTools == ["write_file", "read_file"])

        let rendered = capsule.render()
        #expect(rendered.hasPrefix("# Task handoff capsule"))
        #expect(rendered.contains("## Task control plane"))
        #expect(rendered.contains("### Goal"))
        #expect(rendered.contains("## Recent task conversation"))
        #expect(rendered.contains("## Continuation contract"))
        #expect(!rendered.contains("sk-example-0000000000000000"), "obvious key must be redacted")
        #expect(rendered.contains("[REDACTED]"))
        let reparsed = try HandoffCapsule.parse(rendered)
        #expect(reparsed.sourceSession == capsule.sourceSession)
        #expect(reparsed.goal == capsule.goal)
        #expect(reparsed.plan == capsule.plan)
        #expect(reparsed.artifacts == capsule.artifacts)
        #expect(reparsed.messages.count == 3)
        #expect(reparsed.messages[2].isContinuation == true)
        #expect(reparsed.sourceSession == "session-abc")

        let prompt = capsule.continuationPrompt()
        #expect(prompt.contains("[Continuation handoff]"))
        #expect(prompt.contains("完成 N11"))
        #expect(prompt.contains("Verify files, tests, and artifacts"))

        #expect(throws: CapsuleError.self) {
            _ = try HandoffCapsule.parse("not a capsule")
        }
    }

    @Test("Capsule 导出/导入: HIVE 会话+TaskPlan+产物 → DSH 兼容 md/state → 新 HIVE 线程")
    func capsuleExportImport() throws {
        let root = try artifactTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let dataDir = root.appendingPathComponent("data", isDirectory: true)
        let workspace = root.appendingPathComponent("ws", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dataDir.appendingPathComponent("agent.db").path)
        let thread = "capsule-thread"
        try store.saveMessages(threadID: thread, persona: "assistant", messages: [
            .text(.user, "第一个任务"),
            .text(.assistant, "第一段回复"),
            .text(.user, "继续并保持 sk-example-0000000000000000 私密"),
            .text(.assistant, "继续完成"),
        ])
        let plan = TaskPlan(items: [
            TaskItem(content: "整理产物台账", status: .inProgress, priority: .high, round: 1),
            TaskItem(content: "实现 Capsule", status: .pending, priority: .medium, round: 2),
        ], running: false, runID: "r", revision: 1)
        try store.saveTaskPlan(plan, threadID: thread, persona: "assistant")
        let artifactFile = workspace.appendingPathComponent("report.md")
        try "report body".write(to: artifactFile, atomically: true, encoding: .utf8)
        let ledger = ArtifactLedger(directory: dataDir.appendingPathComponent("artifacts"))
        let artifact = try ledger.record(fileURL: artifactFile, runID: "run-1", threadID: thread, persona: "assistant", tool: "write_file", workspace: workspace)

        let service = HandoffCapsuleService(
            dataDirectory: dataDir,
            artifactsDirectory: dataDir.appendingPathComponent("artifacts"),
            dshDirectory: root.appendingPathComponent("dsh", isDirectory: true)
        )
        let exported = try service.exportCapsule(
            workspace: workspace, threadID: thread, persona: "assistant",
            decisions: ["使用 DSH 兼容格式"], writeDSHCopy: true
        )
        #expect(FileManager.default.fileExists(atPath: exported.path))
        #expect(exported.capsule.goal == "整理产物台账")
        #expect(exported.capsule.plan == ["整理产物台账", "实现 Capsule"])
        #expect(exported.capsule.decisions == ["使用 DSH 兼容格式"])
        #expect(exported.capsule.artifacts.contains { $0.contains("report.md") && $0.contains(artifact.shortHash) })
        #expect(exported.capsule.messages.count == 4)
        #expect(!exported.markdown.contains("sk-example-0000000000000000"))
        #expect(exported.dshPath != nil)
        #expect(FileManager.default.fileExists(atPath: exported.dshPath ?? ""))
        // DSH 状态命名/结构兼容
        let controlPath = try #require(exported.controlStatePath)
        #expect(controlPath.hasSuffix(HandoffCapsuleService.controlKey(for: thread) + ".json"))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: controlPath))) as? [String: Any])
        #expect(object["sessionId"] as? String == thread)
        #expect(object["goal"] as? String == "整理产物台账")
        #expect((object["plan"] as? [String])?.count == 2)
        #expect(object["updatedAt"] != nil)

        // 导入为新的 HIVE 续体线程
        let imported = try service.importCapsule(path: URL(fileURLWithPath: exported.path), workspace: workspace, persona: "assistant", threadID: "imported-thread")
        #expect(imported.threadID == "imported-thread")
        #expect(imported.prompt.contains("[Continuation handoff]"))
        #expect(imported.prompt.contains("整理产物台账"))
        #expect(FileManager.default.fileExists(atPath: imported.savedPath))
        let messages = try #require(try store.loadMessages(threadID: "imported-thread", persona: "assistant"))
        #expect(messages.count == 1)
        #expect(messages.first?.role == .user)
        #expect(messages.first?.content.plainText.contains("[Continuation handoff]") == true)
        let sessions = try store.listSessions(persona: "assistant")
        #expect(sessions.contains { $0.id == "imported-thread" })
        let loadedControl = try #require(service.loadControlState(sessionID: "imported-thread"))
        #expect(loadedControl.goal == "整理产物台账")
        #expect(loadedControl.decisions == ["使用 DSH 兼容格式"])
        #expect(service.listCapsules().count >= 2)

        // 缺失/非法输入
        #expect(throws: CapsuleError.self) {
            _ = try service.importCapsule(path: root.appendingPathComponent("missing.md"), workspace: workspace)
        }
    }
}
