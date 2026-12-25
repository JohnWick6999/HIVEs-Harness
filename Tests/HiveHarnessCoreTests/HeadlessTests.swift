import Foundation
@testable import HiveHarnessCore
import Testing

private struct HeadlessFixture {
    let runner: HeadlessRunner
    let workspace: URL
    let dataDirectory: URL
    let mock: MockLLMClient

    init(mode: HeadlessMode, responses: [LLMResponse], thread: String? = nil) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-headless-\(UUID().uuidString)", isDirectory: true)
        workspace = root.appendingPathComponent("workspace", isDirectory: true)
        dataDirectory = root.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let streamResponses: [[LLMStreamChunk]] = responses.map { response in
            [
                LLMStreamChunk(
                    delta: response.content,
                    toolCallAccumulator: response.toolCalls.isEmpty ? nil : response.toolCalls
                ),
            ]
        }
        mock = MockLLMClient(responses: responses, streamResponses: streamResponses)
        runner = HeadlessRunner(
            workspace: workspace,
            mode: mode,
            dataDirectory: dataDirectory,
            clientOverride: mock,
            keychain: KeychainStore(service: "com.hiveharness.headless.test.\(UUID().uuidString)")
        )
    }

    func cleanup() { try? FileManager.default.removeItem(at: workspace.deletingLastPathComponent()) }
}

private func parseJSON(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

@Suite("N9 CLI / headless / serve", .serialized)
struct HeadlessTests {
    @Test("HeadlessRunner chat: 事件流/outcome JSON/run 台账落盘")
    func runnerChat() async throws {
        let fixture = try HeadlessFixture(mode: .chat, responses: [LLMResponse(content: "Hello from hive")])
        defer { fixture.cleanup() }
        let events = HeadlessEventCollector()
        let outcome = try await fixture.runner.run(
            message: "你好",
            persona: "assistant",
            threadID: "t-chat",
            onEvent: { events.record($0) }
        )
        #expect(outcome.result.reply == "Hello from hive")
        #expect(outcome.threadID == "t-chat")
        #expect(outcome.mode == .chat)
        #expect(outcome.runID != nil)
        #expect(events.count > 0)
        #expect(events.types.contains("chunk"))

        let json = HeadlessJSON.outcome(outcome)
        #expect(json["type"] as? String == "outcome")
        #expect(json["ok"] as? Bool == true)
        #expect(json["reply"] as? String == "Hello from hive")
        #expect(json["mode"] as? String == "chat")
        #expect(json["thread_id"] as? String == "t-chat")
        #expect(json["run_id"] as? String == outcome.runID)
        #expect(json["trace"] is [Any])

        let store = try SQLiteStore(path: fixture.dataDirectory.appendingPathComponent("agent.db").path)
        let run = try #require(try store.loadRun(id: outcome.runID ?? ""))
        #expect(run.status == .completed)
        #expect(run.threadID == "t-chat")
        #expect(run.replyPreview.contains("Hello from hive"))
    }

    @Test("chat 模式只读: write_file 不可用, 不产生文件")
    func chatReadOnly() async throws {
        let fixture = try HeadlessFixture(mode: .chat, responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"note.txt","content":"nope"}"#)]),
            LLMResponse(content: "done"),
        ])
        defer { fixture.cleanup() }
        let outcome = try await fixture.runner.run(message: "帮我写文件", threadID: "t-ro")
        #expect(outcome.result.reply == "done")
        #expect(!FileManager.default.fileExists(atPath: fixture.workspace.appendingPathComponent("note.txt").path))
        // 工具调用被拒绝后 trace 保留错误
        #expect(outcome.result.trace.contains { $0.tool == "write_file" && $0.result.contains("未知") || $0.result.contains("不允许") || $0.result.contains("禁") })
    }

    @Test("sandbox 模式: 工作区写入成功; 白名单 run_command 在 Seatbelt 中执行")
    func sandboxControlledExecution() async throws {
        let fixture = try HeadlessFixture(mode: .sandbox, responses: [
            LLMResponse(content: "", toolCalls: [
                ToolCall(name: "write_file", arguments: #"{"path":"note.txt","content":"headless write"}"#),
                ToolCall(name: "run_command", arguments: #"{"command":"echo hive-headless-ok"}"#),
            ]),
            LLMResponse(content: "完成"),
        ])
        defer { fixture.cleanup() }
        let outcome = try await fixture.runner.run(message: "写文件并运行 echo", threadID: "t-sandbox")
        #expect(outcome.result.reply == "完成")
        let file = fixture.workspace.appendingPathComponent("note.txt")
        #expect(try String(contentsOf: file, encoding: .utf8) == "headless write")
        let command = try #require(outcome.result.trace.first { $0.tool == "run_command" })
        #expect(command.result.contains("hive-headless-ok"))
        #expect(!command.result.contains("工具执行失败"))
        #expect(outcome.mode == .sandbox)
        #expect(outcome.runID != nil)

        // 非交互 headless 没有审批: 需要审批的命令(不在白名单)应被拒绝
        let denied = try HeadlessFixture(mode: .sandbox, responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "run_command", arguments: #"{"command":"whoami"}"#)]),
            LLMResponse(content: "完成"),
        ])
        defer { denied.cleanup() }
        let deniedOutcome = try await denied.runner.run(message: "运行 whoami", threadID: "t-denied")
        let whoami = try #require(deniedOutcome.result.trace.first { $0.tool == "run_command" })
        #expect(whoami.result.contains("工具执行失败") || whoami.result.contains("审批"))
    }

    @Test("ServeRouter: chat 默认只读; health 无鉴权; run/stream 需 token; 错误码")
    func serveRouterHTTP() async throws {
        let fixture = try HeadlessFixture(mode: .chat, responses: [
            LLMResponse(content: "serve reply"),
            LLMResponse(content: "serve reply 2"),
        ])
        defer { fixture.cleanup() }
        let token = "test-token-1234567890"
        let router = ServeRouter(mode: .chat, token: token, workspace: fixture.workspace, runner: fixture.runner)
        let server = HeadlessHTTPServer(handler: { request in await router.handle(request) })
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let base = "http://127.0.0.1:\(port)"
        let session = URLSession(configuration: .ephemeral)

        let (healthData, healthResponse) = try await session.data(from: URL(string: "\(base)/health")!)
        #expect((healthResponse as? HTTPURLResponse)?.statusCode == 200)
        let health = parseJSON(healthData)
        #expect(health["ok"] as? Bool == true)
        #expect(health["mode"] as? String == "chat")
        #expect(health["read_only"] as? Bool == true)

        func request(_ path: String, method: String = "POST", body: Data? = nil, token: String? = nil) async throws -> (Int, Data) {
            var request = URLRequest(url: URL(string: base + path)!)
            request.httpMethod = method
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let (data, response) = try await session.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        }

        let body = try JSONSerialization.data(withJSONObject: ["message": "hi", "thread_id": "serve-1"])
        let (unauth, unauthData) = try await request("/v1/run", body: body)
        #expect(unauth == 401)
        #expect(parseJSON(unauthData)["error"] != nil)

        let (ok, okData) = try await request("/v1/run", body: body, token: token)
        #expect(ok == 200)
        let result = parseJSON(okData)
        #expect(result["reply"] as? String == "serve reply")
        #expect(result["thread_id"] as? String == "serve-1")
        #expect(result["type"] as? String == "outcome")

        let (wrongMethod, _) = try await request("/v1/run", method: "GET", token: token)
        #expect(wrongMethod == 405)
        let (badBody, _) = try await request("/v1/run", body: Data("not-json".utf8), token: token)
        #expect(badBody == 400)
        let (notFound, _) = try await request("/nope", method: "GET")
        #expect(notFound == 404)

        // NDJSON stream
        let (streamStatus, streamData) = try await request("/v1/run/stream", body: body, token: token)
        #expect(streamStatus == 200)
        let lines = String(data: streamData, encoding: .utf8)?.split(separator: "\n").map(String.init) ?? []
        let objects = lines.compactMap { line -> [String: Any]? in
            guard let data = line.data(using: .utf8) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        let types = objects.compactMap { $0["type"] as? String }
        #expect(types.contains("chunk"))
        #expect(types.contains("finished"))
        #expect(types.contains("outcome"))
        let last = try #require(objects.last)
        #expect(last["type"] as? String == "outcome")
        #expect(last["reply"] as? String == "serve reply 2")
    }

    @Test("serve sandbox 必须 token; chat 无 token 只读可用")
    func serveSandboxAuth() async throws {
        let fixture = try HeadlessFixture(mode: .sandbox, responses: [LLMResponse(content: "ok")])
        defer { fixture.cleanup() }
        let body = try JSONSerialization.data(withJSONObject: ["message": "hi"])
        func call(_ router: ServeRouter, token: String? = nil) async -> Int {
            var headers: [String: String] = [:]
            if let token { headers["authorization"] = "Bearer \(token)" }
            let response = await router.handle(HTTPRequest(method: "POST", path: "/v1/run", headers: headers, body: body))
            switch response {
            case .response(let http): return http.status
            case .stream: return 200
            }
        }
        // sandbox 且未配置 token → 403
        let noToken = ServeRouter(mode: .sandbox, token: nil, workspace: fixture.workspace, runner: fixture.runner)
        #expect(await call(noToken) == 403)
        // 配置 token 后,无/错 token → 401,正确 → 200
        let withToken = ServeRouter(mode: .sandbox, token: "test-token-1234567890", workspace: fixture.workspace, runner: fixture.runner)
        #expect(await call(withToken) == 401)
        #expect(await call(withToken, token: "wrong-token-12345678") == 401)
        #expect(await call(withToken, token: "test-token-1234567890") == 200)

        // chat 无 token: 只读 loopback 可运行
        let chatFixture = try HeadlessFixture(mode: .chat, responses: [LLMResponse(content: "ro")])
        defer { chatFixture.cleanup() }
        let chatRouter = ServeRouter(mode: .chat, token: nil, workspace: chatFixture.workspace, runner: chatFixture.runner)
        #expect(await call(chatRouter) == 200)
        let health = await chatRouter.handle(HTTPRequest(method: "GET", path: "/health"))
        if case .response(let http) = health {
            let healthJSON = parseJSON(http.body)
            #expect(healthJSON["auth_required"] as? Bool == false)
            #expect(healthJSON["read_only"] as? Bool == true)
        } else {
            Issue.record("health should be a plain response")
        }
    }
}

private final class HeadlessEventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _types: [String] = []

    func record(_ event: AgentStreamEvent) {
        let type: String
        switch event {
        case .chunk: type = "chunk"
        case .toolCalled: type = "tool"
        case .planUpdated: type = "plan"
        case .contextUpdated: type = "context"
        case .fallback: type = "fallback"
        case .limitReached: type = "limit"
        case .finished: type = "finished"
        }
        lock.lock(); _types.append(type); lock.unlock()
    }

    var types: [String] { lock.lock(); defer { lock.unlock() }; return _types }
    var count: Int { types.count }
}
