import Foundation
@testable import HiveHarnessCore
import Testing

/// 脚本化 Mock LLM:按顺序弹出预设响应(含流式),并记录收到的消息。
final class MockLLMClient: LLMClient, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [LLMResponse]
    private var streamResponses: [[LLMStreamChunk]]
    private var captured: [[ChatMessage]] = []
    private var capturedTools: [[String]] = []

    init(responses: [LLMResponse], streamResponses: [[LLMStreamChunk]] = []) {
        self.responses = responses
        self.streamResponses = streamResponses
    }

    func chat(messages: [ChatMessage], tools: [ToolSpec]?) async throws -> LLMResponse {
        lock.withLock {
            captured.append(messages)
            capturedTools.append(tools?.map(\.name) ?? [])
            if responses.isEmpty { return LLMResponse(content: "(默认回复)") }
            return responses.removeFirst()
        }
    }

    func stream(messages: [ChatMessage], tools: [ToolSpec]?) -> AsyncThrowingStream<LLMStreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let chunks = lock.withLock {
                captured.append(messages)
                capturedTools.append(tools?.map(\.name) ?? [])
                if streamResponses.isEmpty { return [LLMStreamChunk]() }
                return streamResponses.removeFirst()
            }
            for chunk in chunks {
                continuation.yield(chunk)
            }
            continuation.finish()
        }
    }

    func embed(text: String) async throws -> [Double]? { nil }

    func capturedMessages() -> [[ChatMessage]] {
        lock.withLock { captured }
    }

    func capturedToolNames() -> [[String]] {
        lock.withLock { capturedTools }
    }
}

func makeAgentFixture(
    responses: [LLMResponse],
    config: AppConfig = .default,
    keychain: any KeychainStoring = KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
    skillCatalog: String = "",
    approvalHandler: ApprovalHandler? = nil,
    checkpointStore: WorkspaceCheckpointStore? = nil,
    toolsOverride: [any Tool]? = nil,
    diagnosticsService: DiagnosticsService? = nil,
    costLedgerDirectory: URL? = nil,
    artifactLedgerDirectory: URL? = nil
) throws -> (loop: AgentLoop, store: SQLiteStore, workspace: URL, mock: MockLLMClient) {
    let ws = FileManager.default.temporaryDirectory
        .appendingPathComponent("hiveharness-agent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)

    let dbDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hiveharness-db-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
    let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)

    let mock = MockLLMClient(responses: responses)
    let loop = AgentLoop(
        store: store,
        config: config,
        keychain: keychain,
        personas: PersonaStore(),
        workspace: ws,
        clientOverride: mock,
        toolsOverride: toolsOverride,
        approvalHandler: approvalHandler,
        workspaceCheckpointStore: checkpointStore,
        skillCatalog: skillCatalog,
        diagnosticsService: diagnosticsService,
        costLedgerDirectory: costLedgerDirectory,
        artifactLedgerDirectory: artifactLedgerDirectory
    )
    return (loop, store, ws, mock)
}

@Suite("AgentLoop")
struct AgentLoopTests {
    @Test("工具循环:调用工具后完成回复")
    func toolLoop() async throws {
        let args = #"{"path":"note.txt","content":"你好"}"#
        let fixture = try makeAgentFixture(responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: args)]),
            LLMResponse(content: "已写入文件"),
        ])
        let result = try await fixture.loop.invoke(message: "帮我写个文件")

        #expect(result.reply == "已写入文件")
        #expect(result.engine == "tool-loop")
        #expect(result.trace.count == 1)
        #expect(result.trace.first?.tool == "write_file")
        #expect(result.trace.first?.result.contains("已写入") == true)

        // 文件真实写入工作区
        let content = try String(contentsOf: fixture.workspace.appendingPathComponent("note.txt"), encoding: .utf8)
        #expect(content == "你好")

        // 检查点保存(user + assistant(tool_calls) + tool + 最终 assistant)
        let saved = try fixture.store.loadMessages(threadID: "persona:assistant", persona: "assistant")
        #expect(saved?.count == 4)
        #expect(saved?.map(\.role) == [.user, .assistant, .tool, .assistant])

        // 聊天记录落库
        #expect(try fixture.store.listChatRecords().count == 2)
    }

    @Test("轮次上限:自动总结而不是硬停止")
    func roundLimit() async throws {
        var config = AppConfig.default
        config.agent.maxRounds = 2
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "list_dir", arguments: "{}")]),
                LLMResponse(content: "", toolCalls: [ToolCall(name: "list_dir", arguments: "{}")]),
                LLMResponse(content: "已基于已有结果总结"),
            ],
            config: config
        )
        let result = try await fixture.loop.invoke(message: "一直列目录")

        #expect(result.reply == "已基于已有结果总结")
        #expect(result.engine == "tool-loop-final")
        #expect(result.trace.count == 2)
        #expect(result.modelCalls == 3)
        #expect(fixture.mock.capturedToolNames().last?.isEmpty == true)
    }

    @Test("单次响应多个工具调用会全部执行并继续")
    func multipleToolCalls() async throws {
        var config = AppConfig.default
        config.agent.maxRounds = 3
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(
                    content: "",
                    toolCalls: [
                        ToolCall(name: "list_dir", arguments: "{}"),
                        ToolCall(name: "list_dir", arguments: "{\"path\":\".\"}"),
                    ]
                ),
                LLMResponse(content: "两个工具都完成了"),
            ],
            config: config
        )
        let result = try await fixture.loop.invoke(message: "同时列两次目录")

        #expect(result.reply == "两个工具都完成了")
        #expect(result.trace.count == 2)
        #expect(result.modelCalls == 2)
    }

    @Test("无 API Key 时本地回退")
    func localFallback() async throws {
        // 不注入 clientOverride:走 config 构建路径,空 key 触发回退
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let keychain = KeychainStore(service: "com.hiveharness.empty.\(UUID().uuidString)")

        let loop = AgentLoop(store: store, config: .default, keychain: keychain, workspace: ws)
        let result = try await loop.invoke(message: "你好")

        #expect(result.reply.contains("本地回退"))
        #expect(result.engine == "local-fallback")
    }

    @Test("长消息自动写入长期记忆")
    func autoMemory() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "好的,记住了")])
        let longMessage = "用户喜欢喝冰美式咖啡每天一杯不加糖"
        _ = try await fixture.loop.invoke(message: longMessage)

        // v2:自动捕获先进入待复核,不直接进入检索/上下文;采纳后才生效。
        let pending = try fixture.store.listMemories(persona: "assistant", status: .pending)
        let memory = try #require(pending.first { $0.content == longMessage })
        #expect(try fixture.store.searchMemories(query: "冰美式", persona: "assistant", topK: 3).isEmpty)
        #expect(try fixture.store.approveMemory(id: memory.id))
        let results = try fixture.store.searchMemories(query: "冰美式", persona: "assistant", topK: 3)
        #expect(results.contains { $0.content == longMessage })
    }

    @Test("人格与记忆注入系统提示词")
    func personaInjection() async throws {
        // 自定义人格目录
        let personaDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-personas-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: personaDir, withIntermediateDirectories: true)
        let personaJSON = """
        {
          "meta": {"name": "测试酱", "description": "测试用", "version": "1.0"},
          "character": {"name": "测试酱", "personality": "认真", "brother_qqid": "", "catchphrases": "明白"},
          "system_prompt": {"template": "你是{name},一个{personality}的助手,口头禅是{catchphrases}"}
        }
        """
        try personaJSON.write(to: personaDir.appendingPathComponent("test.json"), atomically: true, encoding: .utf8)

        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        _ = try store.addMemory(persona: "test", content: "用户喜欢抹茶", kind: "long_term")

        let mock = MockLLMClient(responses: [LLMResponse(content: "好的")])
        var config = AppConfig.default
        config.agent.defaultPersona = "test"
        let loop = AgentLoop(
            store: store,
            config: config,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            personas: PersonaStore(directory: personaDir),
            workspace: ws,
            clientOverride: mock
        )
        _ = try await loop.invoke(message: "用户喜欢抹茶,是吗")

        let request = mock.capturedMessages().first ?? []
        let prompt = request.map(\.content.plainText).joined(separator: "\n")
        #expect(prompt.contains("你是测试酱,一个认真的助手"))
        #expect(prompt.contains("口头禅是明白"))
        #expect(prompt.contains("用户喜欢抹茶"))
    }

    @Test("流式:文本增量与 finished 事件")
    func streamChunks() async throws {
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let mock = MockLLMClient(
            responses: [],
            streamResponses: [[
                LLMStreamChunk(delta: "你"),
                LLMStreamChunk(delta: "好"),
                LLMStreamChunk(delta: "呀"),
            ]]
        )
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.test.\(UUID().uuidString)"),
            workspace: ws,
            clientOverride: mock
        )

        var text = ""
        var finished: AgentResult?
        for try await event in await loop.stream(message: "嗨") {
            switch event {
            case .chunk(let delta):
                text += delta
            case .finished(let result):
                finished = result
            case .fallback, .toolCalled, .limitReached, .planUpdated, .contextUpdated:
                break
            }
        }
        #expect(text == "你好呀")
        #expect(finished?.reply == "你好呀")
        #expect(finished?.engine == "tool-stream")
    }

    @Test("流式:无 API Key 发出 fallback 事件")
    func streamFallback() async throws {
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hiveharness-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dbDir.appendingPathComponent("agent.db").path)
        let loop = AgentLoop(
            store: store,
            config: .default,
            keychain: KeychainStore(service: "com.hiveharness.empty.\(UUID().uuidString)"),
            workspace: ws
        )

        var gotFallback = false
        var gotFinished = false
        for try await event in await loop.stream(message: "测试") {
            switch event {
            case .fallback(let text):
                gotFallback = text.contains("本地回退")
            case .finished(let result):
                gotFinished = result.engine == "local-fallback"
            default:
                break
            }
        }
        #expect(gotFallback)
        #expect(gotFinished)
    }

    @Test("技能目录注入系统提示词")
    func skillCatalogInjection() async throws {
        let fixture = try makeAgentFixture(
            responses: [LLMResponse(content: "好")],
            skillCatalog: "- code-review: 代码审查 — 审查代码"
        )
        _ = try await fixture.loop.invoke(message: "你好")
        let request = fixture.mock.capturedMessages().first ?? []
        #expect(request.contains { $0.content.plainText.contains("[技能]") })
        #expect(request.contains { $0.content.plainText.contains("code-review") })
    }

    @Test("内置人格资源加载")
    func bundledPersonas() {
        let store = PersonaStore()
        let personas = store.listPersonas()
        #expect(personas.count >= 5)
        #expect(store.load(id: "assistant") != nil)
        let prompt = store.load(id: "assistant")?.buildSystemPrompt() ?? ""
        #expect(prompt.contains("HIVE"))
    }
}
