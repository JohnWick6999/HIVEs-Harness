import Foundation
@testable import HiveHarnessCore
import Testing

private struct CheckpointFixture {
    let root: URL
    let workspace: URL
    let store: WorkspaceCheckpointStore

    init(retention: Int = 100) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-checkpoint-test-\(UUID().uuidString)", isDirectory: true)
        workspace = root.appendingPathComponent("workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        store = WorkspaceCheckpointStore(
            directory: root.appendingPathComponent("checkpoints", isDirectory: true),
            retentionLimit: retention
        )
    }

    func write(_ relative: String, _ content: String) throws {
        let url = workspace.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    func text(_ relative: String) -> String? {
        try? String(contentsOf: workspace.appendingPathComponent(relative), encoding: .utf8)
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

private func beginCheckpoint(_ fixture: CheckpointFixture, runID: String) throws -> WorkspaceCheckpointRecorder {
    try fixture.store.begin(
        runID: runID,
        threadID: "thread-1",
        persona: "assistant",
        workspace: fixture.workspace
    )
}

@Suite("文件级 Checkpoint / Rewind（N3）")
struct WorkspaceCheckpointTests {
    @Test("一轮内修改/新增/删除: 捕获 diff 与前后内容")
    func capturesChanges() throws {
        let fixture = try CheckpointFixture()
        defer { fixture.cleanup() }
        try fixture.write("a.txt", "A before")
        try fixture.write("b.txt", "B before")
        let recorder = try beginCheckpoint(fixture, runID: "run-1")
        try fixture.write("a.txt", "A after")
        try FileManager.default.removeItem(at: fixture.workspace.appendingPathComponent("b.txt"))
        try fixture.write("c.txt", "C new")
        let checkpoint = try recorder.finalize()

        let loaded = try #require(try fixture.store.loadCheckpoint(runID: "run-1"))
        #expect(loaded == checkpoint)
        #expect(loaded.entries.map(\.relativePath) == ["a.txt", "b.txt", "c.txt"])
        #expect(loaded.entries.map(\.changeKind) == ["modified", "deleted", "added"])
        let a = try #require(loaded.entries.first { $0.relativePath == "a.txt" })
        #expect(fixture.store.content(hash: a.beforeHash) == "A before")
        #expect(fixture.store.content(hash: a.afterHash) == "A after")
        #expect(a.beforeHash != a.afterHash)
        let b = try #require(loaded.entries.first { $0.relativePath == "b.txt" })
        #expect(b.beforeHash != nil)
        #expect(b.afterHash == nil)
        #expect(fixture.store.content(hash: b.beforeHash) == "B before")
        let c = try #require(loaded.entries.first { $0.relativePath == "c.txt" })
        #expect(c.beforeHash == nil)
        #expect(fixture.store.content(hash: c.afterHash) == "C new")
        #expect(loaded.manifestFileCount == 2)
        #expect(!loaded.truncated)
        #expect(loaded.status == "completed")
    }

    @Test("单文件恢复: 校验当前 hash, 防覆盖用户后续修改; force 可覆盖")
    func restoreFileAndConflict() throws {
        let fixture = try CheckpointFixture()
        defer { fixture.cleanup() }
        try fixture.write("a.txt", "A before")
        try fixture.write("b.txt", "B before")
        let recorder = try beginCheckpoint(fixture, runID: "run-file")
        try fixture.write("a.txt", "A after")
        try FileManager.default.removeItem(at: fixture.workspace.appendingPathComponent("b.txt"))
        try fixture.write("c.txt", "C new")
        _ = try recorder.finalize()

        // 用户在本轮之后又改了 a → 默认拒绝恢复
        try fixture.write("a.txt", "A user later")
        #expect(throws: WorkspaceCheckpointError.self) {
            _ = try fixture.store.restoreFile(runID: "run-file", relativePath: "a.txt")
        }
        #expect(fixture.text("a.txt") == "A user later")

        // 强制恢复 a 到本轮之前
        let forced = try fixture.store.restoreFile(runID: "run-file", relativePath: "a.txt", force: true)
        #expect(forced.restored == ["a.txt"])
        #expect(fixture.text("a.txt") == "A before")

        // 未再改动的文件可直接恢复
        let deleted = try fixture.store.restoreFile(runID: "run-file", relativePath: "b.txt")
        #expect(deleted.restored == ["b.txt"])
        #expect(fixture.text("b.txt") == "B before")
        let added = try fixture.store.restoreFile(runID: "run-file", relativePath: "c.txt")
        #expect(added.deleted == ["c.txt"])
        #expect(fixture.text("c.txt") == nil)

        #expect(throws: WorkspaceCheckpointError.self) {
            _ = try fixture.store.restoreFile(runID: "run-file", relativePath: "missing.txt")
        }
        #expect(throws: WorkspaceCheckpointError.self) {
            _ = try fixture.store.restoreFile(runID: "run-file", relativePath: "../escape.txt")
        }
    }

    @Test("整轮恢复先预检冲突: 有冲突不写入任何文件; force 恢复全部")
    func restoreTurnPreflight() throws {
        let fixture = try CheckpointFixture()
        defer { fixture.cleanup() }
        try fixture.write("a.txt", "A before")
        try fixture.write("b.txt", "B before")
        let recorder = try beginCheckpoint(fixture, runID: "run-turn")
        try fixture.write("a.txt", "A after")
        try FileManager.default.removeItem(at: fixture.workspace.appendingPathComponent("b.txt"))
        try fixture.write("c.txt", "C new")
        _ = try recorder.finalize()

        // 用户改动 c,造成恢复冲突
        try fixture.write("c.txt", "C user later")
        #expect(throws: WorkspaceCheckpointError.self) {
            _ = try fixture.store.restoreTurn(runID: "run-turn")
        }
        // 预检失败: a 仍是 after, b 仍不存在, c 仍是用户版本
        #expect(fixture.text("a.txt") == "A after")
        #expect(fixture.text("b.txt") == nil)
        #expect(fixture.text("c.txt") == "C user later")

        let report = try fixture.store.restoreTurn(runID: "run-turn", force: true)
        #expect(Set(report.restored) == Set(["a.txt", "b.txt"]))
        #expect(report.deleted == ["c.txt"])
        #expect(fixture.text("a.txt") == "A before")
        #expect(fixture.text("b.txt") == "B before")
        #expect(fixture.text("c.txt") == nil)
    }

    @Test("非 Git 工作区可用; 忽略构建/依赖/隐藏文件与工作区外 symlink")
    func ignoresNoiseAndSymlinks() throws {
        let fixture = try CheckpointFixture()
        defer { fixture.cleanup() }
        try fixture.write("src/main.swift", "let a = 1")
        try fixture.write("node_modules/pkg/index.js", "module.exports = 1")
        try fixture.write("build/out.txt", "build")
        try fixture.write(".hidden/secret.txt", "hidden")
        let outside = fixture.root.appendingPathComponent("outside.txt")
        try "outside".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: fixture.workspace.appendingPathComponent("link.txt"),
            withDestinationURL: outside
        )
        let recorder = try beginCheckpoint(fixture, runID: "run-noise")
        try fixture.write("src/main.swift", "let a = 2")
        try fixture.write("node_modules/pkg/index.js", "module.exports = 2")
        try fixture.write("build/out.txt", "build2")
        try fixture.write(".hidden/secret.txt", "hidden2")
        let checkpoint = try recorder.finalize()
        #expect(checkpoint.entries.map(\.relativePath) == ["src/main.swift"])
        #expect(checkpoint.entries.first?.changeKind == "modified")
    }

    @Test("保留轮数可配置: 自动清理旧 manifest 与无引用 blob")
    func retentionAndGC() throws {
        let fixture = try CheckpointFixture(retention: 2)
        defer { fixture.cleanup() }
        try fixture.write("a.txt", "v0")
        let r1 = try beginCheckpoint(fixture, runID: "run-1")
        let v0Hash = try #require(try fixture.store.scanWorkspace(fixture.workspace).files["a.txt"]?.hash)
        try fixture.write("a.txt", "v1")
        _ = try r1.finalize()
        let r2 = try beginCheckpoint(fixture, runID: "run-2")
        try fixture.write("a.txt", "v2")
        _ = try r2.finalize()
        let r3 = try beginCheckpoint(fixture, runID: "run-3")
        try fixture.write("a.txt", "v3")
        _ = try r3.finalize()

        let list = try fixture.store.listCheckpoints()
        #expect(list.map(\.runID).sorted() == ["run-2", "run-3"])
        #expect(try fixture.store.loadCheckpoint(runID: "run-1") == nil)
        #expect(fixture.store.content(hash: v0Hash) == nil, "unreferenced old blob should be GC'd")
        #expect(try fixture.store.loadCheckpoint(runID: "run-3")?.entries.first?.changeKind == "modified")
    }

    @Test("AgentLoop 自动为 run 建立检查点, 可用 runID 恢复")
    func agentLoopCheckpoint() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-checkpoint-agent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WorkspaceCheckpointStore(directory: dir.appendingPathComponent("checkpoints", isDirectory: true))
        let args = #"{"path":"note.txt","content":"你好 checkpoint"}"#
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: args)]),
                LLMResponse(content: "已写入"),
            ],
            checkpointStore: store
        )
        _ = try await fixture.loop.invoke(message: "帮我写个文件")
        let run = try #require(try fixture.store.listRuns(persona: "assistant", limit: 5).first)
        let checkpoint = try #require(try store.loadCheckpoint(runID: run.id))
        let entry = try #require(checkpoint.entries.first { $0.relativePath == "note.txt" })
        #expect(entry.changeKind == "added")
        #expect(fixture.workspace.appendingPathComponent("note.txt").path == fixture.workspace.appendingPathComponent("note.txt").path)
        #expect(FileManager.default.fileExists(atPath: fixture.workspace.appendingPathComponent("note.txt").path))

        let report = try store.restoreFile(runID: run.id, relativePath: "note.txt")
        #expect(report.deleted == ["note.txt"])
        #expect(!FileManager.default.fileExists(atPath: fixture.workspace.appendingPathComponent("note.txt").path))
    }
}
