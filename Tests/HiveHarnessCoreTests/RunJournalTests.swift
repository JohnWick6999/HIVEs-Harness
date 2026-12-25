import Foundation
@testable import HiveHarnessCore
import Testing

private struct AlwaysFailingClient: LLMClient {
    func chat(messages: [ChatMessage], tools: [ToolSpec]?) async throws -> LLMResponse {
        throw LLMError.transport("模拟模型失败")
    }

    func stream(messages: [ChatMessage], tools: [ToolSpec]?) -> AsyncThrowingStream<LLMStreamChunk, Error> {
        AsyncThrowingStream { $0.finish(throwing: LLMError.transport("模拟模型失败")) }
    }

    func embed(text: String) async throws -> [Double]? { nil }
}

@Suite("运行日志")
struct RunJournalTests {
    @Test("成功运行写入 started/model/tool/finished 事件")
    func completedRun() async throws {
        let fixture = try makeAgentFixture(responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "list_dir", arguments: "{}")]),
            LLMResponse(content: "完成"),
        ])
        _ = try await fixture.loop.invoke(message: "列目录")

        let runs = try fixture.store.listRuns(
            threadID: "persona:assistant",
            persona: "assistant"
        )
        #expect(runs.count == 1)
        let run = try #require(runs.first)
        #expect(run.status == .completed)
        #expect(run.events.contains { $0.kind == .started })
        #expect(run.events.contains { $0.kind == .model })
        #expect(run.events.contains { $0.kind == .tool && $0.title == "list_dir" })
        #expect(run.events.contains { $0.kind == .finished })
        #expect(run.events.map(\.seq) == Array(1...run.events.count))
    }

    @Test("失败运行记录 failed 与 error 事件")
    func failedRun() async throws {
        let ws = try tempDir()
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-run-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: AlwaysFailingClient()
        )

        await #expect(throws: Error.self) {
            _ = try await loop.invoke(message: "你好")
        }

        let runs = try store.listRuns(persona: "assistant")
        #expect(runs.count == 1)
        #expect(runs.first?.status == .failed)
        #expect(runs.first?.events.contains { $0.kind == .error } == true)
        let saved = try store.loadMessages(threadID: "persona:assistant", persona: "assistant")
        #expect(saved?.map(\.role) == [.user])
        #expect(saved?.first?.content.plainText == "你好")
    }

    @Test("RunRecorder 逐事件回调用于运行中落盘")
    func recorderEventCallback() {
        final class SeenTitles: @unchecked Sendable {
            private let lock = NSLock()
            private var values: [String] = []
            func append(_ value: String) { lock.withLock { values.append(value) } }
            var snapshot: [String] { lock.withLock { values } }
        }
        let seen = SeenTitles()
        let recorder = RunRecorder(threadID: "t", persona: "p")
        recorder.onEvent = { event in seen.append(event.title) }
        recorder.add(.started, title: "开始")
        recorder.add(.model, title: "模型")
        recorder.add(.tool, title: "list_dir")
        #expect(seen.snapshot == ["开始", "模型", "list_dir"])
        #expect(recorder.snapshot(status: .running, model: "").finishedAt == nil)
    }

    @Test("问答事件配对:已回答/未回答")
    func questionAnswerPairing() {
        let answered = RunRecord(
            id: "run-qa",
            threadID: "t",
            persona: "assistant",
            status: .completed,
            events: [
                RunEvent(seq: 1, kind: .started, title: "开始"),
                RunEvent(
                    seq: 2,
                    kind: .question,
                    title: "等待用户回答",
                    detail: "用哪种语言?",
                    metadata: ["context": "影响发布方式"]
                ),
                RunEvent(seq: 3, kind: .answer, title: "用户回答", detail: "用户选择: Swift"),
                RunEvent(seq: 4, kind: .finished, title: "完成"),
            ]
        )
        let pairs = answered.questionAnswers
        #expect(pairs.count == 1)
        #expect(pairs[0].question == "用哪种语言?")
        #expect(pairs[0].context == "影响发布方式")
        #expect(pairs[0].answer == "用户选择: Swift")
        #expect(pairs[0].answeredAt != nil)

        let unanswered = RunRecord(
            id: "run-qa-2",
            threadID: "t",
            persona: "assistant",
            status: .completed,
            events: [
                RunEvent(seq: 1, kind: .question, title: "等待用户回答", detail: "继续吗?"),
            ]
        )
        #expect(unanswered.questionAnswers.count == 1)
        #expect(unanswered.questionAnswers[0].answer == nil)
    }

    @Test("事件回放游标:单步/跳转/重置")
    func replayCursor() {
        let run = RunRecord(
            id: "run-replay",
            threadID: "t",
            persona: "p",
            status: .completed,
            events: [
                RunEvent(seq: 1, kind: .started, title: "开始"),
                RunEvent(seq: 2, kind: .tool, title: "list_dir"),
                RunEvent(seq: 3, kind: .finished, title: "完成"),
            ]
        )
        var replay = RunReplay(run: run)
        #expect(replay.cursor == 0)
        #expect(replay.visibleEvents.isEmpty)
        #expect(replay.step()?.seq == 1)
        #expect(replay.visibleEvents.count == 1)
        replay.jump(to: 2)
        #expect(replay.cursor == 2)
        #expect(replay.current?.seq == 2)
        replay.toEnd()
        #expect(replay.isFinished)
        #expect(replay.visibleEvents.count == 3)
        replay.reset()
        #expect(replay.cursor == 0)
    }

    @Test("保存/读取/删除运行记录")
    func storeRoundtrip() throws {
        let store = try SQLiteStore(
            path: FileManager.default.temporaryDirectory
                .appendingPathComponent("hiveharness-run-\(UUID().uuidString).db").path
        )
        let run = RunRecord(
            id: "run-1",
            threadID: "t",
            persona: "p",
            status: .completed,
            model: "m",
            events: [
                RunEvent(seq: 1, kind: .started, title: "开始"),
                RunEvent(seq: 2, kind: .finished, title: "完成"),
            ]
        )
        try store.saveRun(run)
        #expect(try store.listRuns(persona: "p").count == 1)
        #expect(try store.loadRun(id: "run-1")?.events.count == 2)

        try store.deleteRun(id: "run-1")
        #expect(try store.listRuns(persona: "p").isEmpty)
    }
    @Test("流式失败保留部分 assistant 输出")
    func streamingFailureKeepsPartialReply() async throws {
        struct PartialFailingClient: LLMClient {
            func chat(messages: [ChatMessage], tools: [ToolSpec]?) async throws -> LLMResponse {
                throw LLMError.transport("模拟断线")
            }
            func stream(messages: [ChatMessage], tools: [ToolSpec]?) -> AsyncThrowingStream<LLMStreamChunk, Error> {
                AsyncThrowingStream { continuation in
                    continuation.yield(LLMStreamChunk(delta: "这是失败前的一部分输出"))
                    continuation.finish(throwing: LLMError.transport("模拟断线"))
                }
            }
            func embed(text: String) async throws -> [Double]? { nil }
        }
        let ws = try tempDir()
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-partial-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: PartialFailingClient()
        )
        await #expect(throws: Error.self) {
            for try await _ in await loop.stream(message: "测试部分输出", threadID: "t-partial") {}
        }
        let saved = try store.loadMessages(threadID: "t-partial", persona: "assistant")
        #expect(saved?.map(\.role) == [.user, .assistant])
        #expect(saved?.last?.content.plainText == "这是失败前的一部分输出")
        let run = try store.listRuns(threadID: "t-partial", persona: "assistant").first
        #expect(run?.status == .failed)
        #expect(run?.replyPreview.contains("这是失败前的一部分输出") == true)
    }

    @Test("启动恢复: running 运行标记为 interrupted 并保留事件")
    func interruptedRecovery() throws {
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-interrupt-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let original = RunRecord(
            id: "run-running",
            threadID: "t",
            persona: "p",
            status: .running,
            events: [RunEvent(seq: 1, kind: .started, title: "开始")]
        )
        try store.saveRun(original)
        let recovered = try store.recoverInterruptedRuns()
        #expect(recovered.count == 1)
        #expect(recovered.first?.status == .interrupted)
        let loaded = try #require(try store.loadRun(id: "run-running"))
        #expect(loaded.status == .interrupted)
        #expect(loaded.finishedAt != nil)
        #expect(loaded.events.last?.kind == .error)
        #expect(loaded.events.map(\.seq) == [1, 2])
        #expect(try store.recoverInterruptedRuns().isEmpty)
    }

    @Test("原始 checkpoint 不再硬截断 40 条")
    func fullHistoryIsKept() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "收到")])
        let history: [ChatMessage] = (0..<45).map { index in
            ChatMessage(role: index.isMultiple(of: 2) ? .user : .assistant, content: .text("历史 \(index)"))
        }
        try fixture.store.saveMessages(
            threadID: "persona:assistant",
            persona: "assistant",
            messages: history
        )
        _ = try await fixture.loop.invoke(message: "最后的问题")
        let saved = try fixture.store.loadMessages(threadID: "persona:assistant", persona: "assistant")
        #expect(saved?.count == 47)
        #expect(saved?.first?.content.plainText == "历史 0")
        #expect(saved?.last?.content.plainText == "收到")
    }

}
