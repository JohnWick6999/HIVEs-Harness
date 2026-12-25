import Foundation
@testable import HiveHarnessCore
import Testing

private func toolArgs(_ dict: [String: Any]) -> [String: AnyCodable] {
    dict.mapValues { AnyCodable($0) }
}

private func tmpWS() throws -> URL {
    let ws = FileManager.default.temporaryDirectory.appendingPathComponent("hive-tools-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
    return ws
}

@Suite("Beta 实用工具（本地/只读）")
struct UtilityToolsTests {
    @Test("calc: 四则/括号/幂/函数；除零与代码注入报错")
    func calculator() async throws {
        let tool = CalculatorTool()
        #expect(try await tool.run(arguments: toolArgs(["expression": "(1+2)*3/4"])).text == "2.25")
        #expect(try await tool.run(arguments: toolArgs(["expression": "sqrt(16)+max(2,3)"])).text == "7")
        #expect(try await tool.run(arguments: toolArgs(["expression": "2^10"])).text == "1024")
        #expect(try await tool.run(arguments: toolArgs(["expression": "round(2.6)+min(1,2)"])).text == "4")
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["expression": "1/0"])) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["expression": "import os"])) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["expression": "2+"])) }
    }

    @Test("json_query: 内联/文件、路径/数组/长度；无效 JSON/路径报错")
    func jsonQuery() async throws {
        let ws = try tmpWS(); defer { try? FileManager.default.removeItem(at: ws) }
        let tool = JSONQueryTool(workspace: ws, policy: FileAccessPolicy(mode: .chat))
        let json = #"{"users":[{"name":"Ada","age":36},{"name":"Linus"}],"meta":{"version":2}}"#
        #expect(try await tool.run(arguments: toolArgs(["json": json, "query": "users[0].name"])).text == "Ada")
        #expect(try await tool.run(arguments: toolArgs(["json": json, "query": "$.users[#]"])).text == "2")
        #expect(try await tool.run(arguments: toolArgs(["json": json, "query": "meta.version"])).text == "2")
        try json.write(to: ws.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        #expect(try await tool.run(arguments: toolArgs(["path": "data.json", "query": "users[1].name"])).text == "Linus")
        let pretty = try await tool.run(arguments: toolArgs(["path": "data.json"])).text
        #expect(pretty.contains("\"version\" : 2"))
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["json": "{oops"])) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["json": json, "query": "users[9].name"])) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["json": json, "query": "missing.key"])) }
    }

    @Test("datetime: 固定时刻/IANA 时区/格式；未知时区报错")
    func datetime() async throws {
        let iso = ISO8601DateFormatter().date(from: "2026-12-26T04:00:00Z")!
        let tool = DateTimeTool(dateProvider: { iso })
        let date = try await tool.run(arguments: toolArgs(["timezone": "Asia/Shanghai", "format": "date"])).text
        #expect(date.hasPrefix("2026-12-26"))
        let time = try await tool.run(arguments: toolArgs(["timezone": "Asia/Shanghai", "format": "time"])).text
        #expect(time.hasPrefix("12:00:00"))
        let unix = try await tool.run(arguments: toolArgs(["format": "unix"])).text
        #expect(unix.hasPrefix(String(Int(iso.timeIntervalSince1970))))
        let human = try await tool.run(arguments: toolArgs(["timezone": "UTC", "format": "human"])).text
        #expect(human.contains("2026-12-26 04:00:00"))
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["timezone": "Mars/Olympus"])) }
    }

    @Test("hash_text / diff_text: 已知摘要、统一 diff、错误输入")
    func hashAndDiff() async throws {
        let ws = try tmpWS(); defer { try? FileManager.default.removeItem(at: ws) }
        let policy = FileAccessPolicy(mode: .chat)
        let hash = HashTextTool(workspace: ws, policy: policy)
        let expected = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        #expect(try await hash.run(arguments: toolArgs(["text": "hello"])).text.contains(expected))
        #expect(try await hash.run(arguments: toolArgs(["text": "hello", "algorithm": "md5"])).text.contains("5d41402abc4b2a76b9719d911017c592"))
        try "hello".write(to: ws.appendingPathComponent("h.txt"), atomically: true, encoding: .utf8)
        #expect(try await hash.run(arguments: toolArgs(["path": "h.txt"])).text.contains(expected))
        await #expect(throws: ToolError.self) { _ = try await hash.run(arguments: toolArgs(["text": "x", "algorithm": "sha512"])) }

        let diff = DiffTextTool(workspace: ws, policy: policy)
        let d = try await diff.run(arguments: toolArgs(["a": "a\nb\nc", "b": "a\nB\nc"])).text
        #expect(d.contains("-b")); #expect(d.contains("+B")); #expect(d.contains(" a"))
        #expect(try await diff.run(arguments: toolArgs(["a": "same", "b": "same"])).text == "无差异(行内容相同)")
        try "one\ntwo\n".write(to: ws.appendingPathComponent("old.txt"), atomically: true, encoding: .utf8)
        try "one\nTWO\n".write(to: ws.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        #expect(try await diff.run(arguments: toolArgs(["path_a": "old.txt", "path_b": "new.txt"])).text.contains("+TWO"))
    }

    @Test("regex: 捕获组/替换/大小写选项；无效正则报错")
    func regex() async throws {
        let ws = try tmpWS(); defer { try? FileManager.default.removeItem(at: ws) }
        let tool = RegexTool(workspace: ws, policy: FileAccessPolicy(mode: .chat))
        let m = try await tool.run(arguments: toolArgs(["pattern": #"(\w+)-(\d+)"#, "text": "foo-12 bar-7"])).text
        #expect(m.contains("共 2 个匹配")); #expect(m.contains("$1: foo")); #expect(m.contains("$2: 12"))
        let replaced = try await tool.run(arguments: toolArgs(["pattern": #"(\w+)-(\d+)"#, "text": "foo-12 bar-7", "mode": "replace", "replacement": "$1:$2"])).text
        #expect(replaced == "foo:12 bar:7")
        let ci = try await tool.run(arguments: toolArgs(["pattern": "HELLO", "text": "hello", "case_insensitive": true])).text
        #expect(ci.contains("hello"))
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: toolArgs(["pattern": "(", "text": "x"])) }
    }
}

private final class OnlineRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    func store(_ r: URLRequest) { lock.lock(); _requests.append(r); lock.unlock() }
    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return _requests }
    var last: URLRequest? { requests.last }
}

private func httpResponse(_ url: URL, _ status: Int) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
}

@Suite("Beta 可选在线工具（Jina / Tavily）")
struct OnlineToolsTests {
    @Test("Jina Reader: 目标 URL 发给 r.jina.ai、返回正文、可选 Bearer；SSRF/私网被拒")
    func jinaExtract() async throws {
        let box = OnlineRequestBox()
        let transport: OnlineHTTPTransport = { request in
            box.store(request)
            return (Data("Hello **world**".utf8), httpResponse(request.url!, 200))
        }
        let tool = WebExtractTool(provider: "jina", apiKey: "", transport: transport, validator: { _ in })
        let result = try await tool.run(arguments: toolArgs(["url": "https://example.com/article"]))
        #expect(result.text.contains("via Jina Reader")); #expect(result.text.contains("Hello **world**"))
        let req = try #require(box.last)
        #expect(req.url?.absoluteString == "https://r.jina.ai/https://example.com/article")
        #expect(req.value(forHTTPHeaderField: "Authorization") == nil)

        let box2 = OnlineRequestBox()
        let withKey = WebExtractTool(provider: "jina", apiKey: "jina-test-key", transport: { request in
            box2.store(request)
            return (Data("ok".utf8), httpResponse(request.url!, 200))
        }, validator: { _ in })
        _ = try await withKey.run(arguments: toolArgs(["url": "https://example.com"]))
        #expect(box2.last?.value(forHTTPHeaderField: "Authorization") == "Bearer jina-test-key")

        // 默认校验器拒绝本机/私网 URL，且不调用 transport。
        let box3 = OnlineRequestBox()
        let guarded = WebExtractTool(provider: "jina", transport: { request in
            box3.store(request)
            return (Data("x".utf8), httpResponse(request.url!, 200))
        })
        await #expect(throws: ToolError.self) { _ = try await guarded.run(arguments: toolArgs(["url": "http://127.0.0.1:8080/secret"])) }
        #expect(box3.requests.isEmpty)
    }

    @Test("Tavily: extract/search 鉴权与解析；缺 Key、缺 query、HTTP 错误")
    func tavily() async throws {
        let box = OnlineRequestBox()
        let transport: OnlineHTTPTransport = { request in
            box.store(request)
            let url = request.url!.absoluteString
            if url.hasSuffix("/extract") {
                return (Data(#"{"results":[{"raw_content":"Extracted body","url":"https://example.com"}]}"#.utf8), httpResponse(request.url!, 200))
            }
            if url.hasSuffix("/search") {
                return (Data(#"{"results":[{"title":"T1","url":"https://one.example","content":"Snippet one"}]}"#.utf8), httpResponse(request.url!, 200))
            }
            return (Data("{}".utf8), httpResponse(request.url!, 404))
        }
        let extract = WebExtractTool(provider: "tavily", apiKey: "tvly-test", transport: transport, validator: { _ in })
        let r = try await extract.run(arguments: toolArgs(["url": "https://example.com/a"]))
        #expect(r.text.contains("via Tavily")); #expect(r.text.contains("Extracted body"))
        let req = try #require(box.last)
        #expect(req.url?.absoluteString == "https://api.tavily.com/extract")
        #expect(req.httpMethod == "POST")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer tvly-test")
        let body = try JSONSerialization.jsonObject(with: try #require(req.httpBody)) as? [String: Any]
        #expect((body?["urls"] as? [String]) == ["https://example.com/a"])

        let search = OnlineSearchTool(apiKey: "tvly-test", transport: transport)
        let s = try await search.run(arguments: toolArgs(["query": "hive harness", "limit": 3]))
        #expect(s.text.contains("[1] T1")); #expect(s.text.contains("https://one.example")); #expect(s.text.contains("Snippet one"))
        let sreq = try #require(box.last)
        #expect(sreq.url?.absoluteString == "https://api.tavily.com/search")
        let sbody = try JSONSerialization.jsonObject(with: try #require(sreq.httpBody)) as? [String: Any]
        #expect((sbody?["query"] as? String) == "hive harness")
        #expect((sbody?["max_results"] as? Int) == 3)

        let noKey = OnlineSearchTool(apiKey: "", transport: transport)
        await #expect(throws: ToolError.self) { _ = try await noKey.run(arguments: toolArgs(["query": "x"])) }
        let noKeyExtract = WebExtractTool(provider: "tavily", apiKey: "", transport: transport, validator: { _ in })
        await #expect(throws: ToolError.self) { _ = try await noKeyExtract.run(arguments: toolArgs(["url": "https://example.com"])) }
        await #expect(throws: ToolError.self) { _ = try await search.run(arguments: toolArgs(["query": "   "])) }
        // HTTP 非 2xx
        let bad = WebExtractTool(provider: "jina", transport: { req in (Data("rate limited".utf8), httpResponse(req.url!, 429)) }, validator: { _ in })
        await #expect(throws: ToolError.self) { _ = try await bad.run(arguments: toolArgs(["url": "https://example.com"])) }
    }

    @Test("live Jina Reader (需显式 HIVE_ONLINE_TOOLS_LIVE=1)", .enabled(if: ProcessInfo.processInfo.environment["HIVE_ONLINE_TOOLS_LIVE"] == "1"))
    func liveJinaExtract() async throws {
        let tool = WebExtractTool(provider: "jina") // 默认公网 URL 校验 + 官方 r.jina.ai 端点
        let result = try await tool.run(arguments: toolArgs(["url": "https://example.com", "max_chars": 3000]))
        #expect(result.text.contains("Example Domain"))
    }
}

@Suite("Beta 工具开关与注册表接线")
struct ToolWiringTests {
    @Test("扩展工具总开关/单项关闭 + 真实 AgentLoop 调用 calc")
    func utilityWiring() async throws {
        var config = AppConfig.default
        config.tools.utilityToolsEnabled = true
        let fixture = try makeAgentFixture(responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "calc", arguments: #"{"expression":"6*7"}"#)]),
            LLMResponse(content: "计算结果是 42"),
        ], config: config)
        let result = try await fixture.loop.invoke(message: "帮我计算 6*7")
        #expect(result.reply == "计算结果是 42")
        #expect(result.trace.first?.tool == "calc")
        #expect(result.trace.first?.result.contains("42") == true)
        let names = fixture.mock.capturedToolNames().first ?? []
        #expect(names.contains("calc")); #expect(names.contains("regex")); #expect(names.contains("json_query"))

        config.tools.utilityToolsEnabled = false
        let off = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config)
        _ = try await off.loop.invoke(message: "帮我计算并查询 JSON")
        let offNames = off.mock.capturedToolNames().first ?? []
        #expect(!offNames.contains("calc")); #expect(!offNames.contains("json_query")); #expect(!offNames.contains("regex"))

        config.tools.utilityToolsEnabled = true
        config.tools.disabledTools = ["calc", "diff_text"]
        let partial = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config)
        _ = try await partial.loop.invoke(message: "帮我计算并查询 JSON")
        let pn = partial.mock.capturedToolNames().first ?? []
        #expect(!pn.contains("calc")); #expect(!pn.contains("diff_text")); #expect(pn.contains("hash_text"))
    }

    @Test("在线工具默认关闭；Jina 注册 web_extract；Tavily 注册 web_extract+online_search")
    func onlineWiring() async throws {
        var config = AppConfig.default
        config.agent.workMode = .full
        config.tools.onlineEnabled = false
        let off = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config)
        _ = try await off.loop.invoke(message: "请联网搜索并提取网页正文")
        let offNames = off.mock.capturedToolNames().first ?? []
        #expect(!offNames.contains("web_extract")); #expect(!offNames.contains("online_search"))

        config.tools.onlineEnabled = true
        config.tools.onlineProvider = "jina"
        let jina = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config)
        _ = try await jina.loop.invoke(message: "请联网搜索并提取网页正文")
        let jinaNames = jina.mock.capturedToolNames().first ?? []
        #expect(jinaNames.contains("web_extract")); #expect(!jinaNames.contains("online_search"))

        config.tools.onlineProvider = "tavily"
        let keychain = KeychainStore(service: "com.hiveharness.tools.test.\(UUID().uuidString)")
        try keychain.setString("tvly-test-key", forKey: ToolSettings.onlineKeychainKey(provider: "tavily"))
        let tavily = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config, keychain: keychain)
        _ = try await tavily.loop.invoke(message: "请联网搜索并提取网页正文")
        let tNames = tavily.mock.capturedToolNames().first ?? []
        #expect(tNames.contains("web_extract")); #expect(tNames.contains("online_search"))

        // 在线工具是外部执行：sandbox 模式不注册（与 web_search 同一边界）
        config.agent.workMode = .sandbox
        let sandbox = try makeAgentFixture(responses: [LLMResponse(content: "ok")], config: config, keychain: keychain)
        _ = try await sandbox.loop.invoke(message: "请联网搜索并提取网页正文")
        let sNames = sandbox.mock.capturedToolNames().first ?? []
        #expect(!sNames.contains("web_extract")); #expect(!sNames.contains("online_search"))
        #expect(sNames.contains("web_search") == false)
    }

    @Test("ToolSettings 编解码默认值：utility 开、online 关、provider=jina；旧配置兼容")
    func settingsCodable() throws {
        let legacy = #"{"agent":{},"cost":{},"providers":{},"models":{},"modelGroups":{}}"#
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacy.utf8))
        #expect(decoded.tools.utilityToolsEnabled)
        #expect(decoded.tools.onlineEnabled == false)
        #expect(decoded.tools.normalizedProvider == "jina")
        var custom = ToolSettings(utilityToolsEnabled: false, disabledTools: ["calc"], onlineEnabled: true, onlineProvider: "tavily")
        let data = try JSONEncoder().encode(custom)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["utility_tools_enabled"] as? Bool == false)
        #expect(object["disabled_tools"] as? [String] == ["calc"])
        #expect(object["online_enabled"] as? Bool == true)
        #expect(object["online_provider"] as? String == "tavily")
        #expect(try JSONDecoder().decode(ToolSettings.self, from: data) == custom)
        custom.onlineProvider = "unknown"
        #expect(custom.normalizedProvider == "jina")
        #expect(ToolSettings.onlineKeychainKey(provider: "tavily") != ToolSettings.onlineKeychainKey(provider: "jina"))
        #expect(EgressGuard.isOutboundUntrustedTool("web_extract"))
        #expect(EgressGuard.isOutboundUntrustedTool("online_search"))
        #expect(EgressGuard.requiresFreshApproval(tainted: true, tool: "web_extract"))
        #expect(EgressGuard.requiresFreshApproval(tainted: false, tool: "web_extract") == false)
    }
}
