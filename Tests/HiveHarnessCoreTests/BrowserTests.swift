import Foundation
@testable import HiveHarnessCore
import Testing

private func browserWorkspace(_ json: String? = nil) throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-browser-ws-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if let json {
        let dir = root.appendingPathComponent(".hive", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try json.write(to: dir.appendingPathComponent("browser.json"), atomically: true, encoding: .utf8)
    }
    return root
}

private func browserConfigJSON(_ domains: [String], enabled: Bool = true) -> String {
    let list = domains.map { "\"\($0)\"" }.joined(separator: ",")
    return "{\"version\":1,\"enabled\":\(enabled),\"allowed_domains\":[\(list)]}"
}

private final class BrowserMockRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    private var _pages: [BrowserPage] = []
    func record(url: URL, page: BrowserPage) {
        lock.lock(); _urls.append(url); _pages.append(page); lock.unlock()
    }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }
    var pages: [BrowserPage] { lock.lock(); defer { lock.unlock() }; return _pages }
}

private struct MockBrowserDriver: BrowserDriver {
    let recorder: BrowserMockRecorder
    let error: BrowserError?
    let blocked: [String]

    init(recorder: BrowserMockRecorder, error: BrowserError? = nil, blocked: [String] = []) {
        self.recorder = recorder
        self.error = error
        self.blocked = blocked
    }

    func open(
        url: URL, policy: BrowserPolicy, configuration: BrowserConfiguration, artifactsDirectory: URL
    ) async throws -> BrowserPage {
        if let error { throw error }
        try FileManager.default.createDirectory(at: artifactsDirectory, withIntermediateDirectories: true)
        let shot = artifactsDirectory.appendingPathComponent("screenshot.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]).write(to: shot)
        let page = BrowserPage(
            finalURL: url, title: "Mock Page", text: "hello from mock browser",
            screenshotPath: shot.path, blockedRequests: blocked
        )
        recorder.record(url: url, page: page)
        return page
    }
}

private let publicBrowserResolver: URLSafety.Resolver = { host in
    if host == "internal.example.com" { return ["127.0.0.1"] }
    return ["93.184.216.34"]
}

@Suite("N8a 受控浏览器", .serialized)
struct BrowserTests {
    @Test("浏览器配置校验与默认关闭")
    func configurationValidation() throws {
        let missing = try browserWorkspace()
        defer { try? FileManager.default.removeItem(at: missing) }
        #expect(try BrowserConfigurationStore(workspace: missing).load() == .disabled)

        let ws = try browserWorkspace(browserConfigJSON(["example.com", "*.example.org"]))
        defer { try? FileManager.default.removeItem(at: ws) }
        let loaded = try BrowserConfigurationStore(workspace: ws).load()
        #expect(loaded.enabled)
        #expect(loaded.allowedDomains == ["example.com", "*.example.org"])
        #expect(loaded.timeoutSeconds == 30)
        #expect(loaded.maxTextChars == 6_000)

        for bad in [
            "{\"version\":2,\"enabled\":true,\"allowed_domains\":[\"example.com\"]}",
            browserConfigJSON([]),
            browserConfigJSON(["*"]),
            browserConfigJSON(["https://example.com"]),
            browserConfigJSON(["example.com/path"]),
            browserConfigJSON(["127.0.0.1"]),
            browserConfigJSON(["example.com", "example.com"]),
            "{\"version\":1,\"enabled\":true,\"allowed_domains\":[\"example.com\"],\"timeout_seconds\":0}",
            "{\"version\":1,\"enabled\":true,\"allowed_domains\":[\"example.com\"],\"max_text_chars\":10}",
        ] {
            let badWS = try browserWorkspace(bad)
            defer { try? FileManager.default.removeItem(at: badWS) }
            #expect(throws: BrowserPolicyError.self) {
                _ = try BrowserConfigurationStore(workspace: badWS).load()
            }
        }
    }

    @Test("域名 allowlist: 精确/子域通配/拒绝后缀伪装; 非 http 与凭据拒绝")
    func allowlistMatching() async throws {
        let config = BrowserConfiguration(
            enabled: true, allowedDomains: ["example.com", "*.allowed.test", "internal.example.com"]
        )
        let policy = BrowserPolicy(configuration: config, dnsResolver: publicBrowserResolver)

        #expect(policy.isAllowedHost("example.com"))
        #expect(policy.isAllowedHost("EXAMPLE.COM"))
        #expect(policy.isAllowedHost("a.allowed.test"))
        #expect(policy.isAllowedHost("a.b.allowed.test"))
        #expect(!policy.isAllowedHost("allowed.test"), "wildcard does not match bare domain")
        #expect(!policy.isAllowedHost("example.com.evil.test"))
        #expect(!policy.isAllowedHost("evil-example.com"))
        #expect(policy.isAllowedNavigation(URL(string: "https://example.com/x?y=1")!))
        #expect(!policy.isAllowedNavigation(URL(string: "http://user:pass@example.com/")!))
        #expect(!policy.isAllowedNavigation(URL(string: "file:///etc/passwd")!))
        #expect(!policy.isAllowedNavigation(URL(string: "https://example.com.evil.test/")!))

        let allowed = await policy.decision(for: "https://example.com/a")
        #expect(allowed == .allow)
        let sub = await policy.decision(for: "http://a.allowed.test/a")
        #expect(sub == .allow)
        let evil = await policy.decision(for: "https://evil.test/a")
        #expect(!evil.isAllowed)
        let dataURL = await policy.decision(for: "data:text/plain,hello")
        #expect(dataURL == .allow)
        let file = await policy.decision(for: "file:///etc/passwd")
        #expect(!file.isAllowed)
        let creds = await policy.decision(for: "https://user:pass@example.com/")
        #expect(!creds.isAllowed)

        // allowlist 内但 DNS 解析到私网:必须阻断
        let internalDecision = await policy.decision(for: "https://internal.example.com/secret")
        #expect(!internalDecision.isAllowed)
        await #expect(throws: BrowserPolicyError.self) {
            try await policy.validateNavigation(URL(string: "https://internal.example.com/secret")!)
        }
        await #expect(throws: BrowserPolicyError.self) {
            try await policy.validateNavigation(URL(string: "https://evil.test/")!)
        }
        try await policy.validateNavigation(URL(string: "https://example.com/")!)
    }

    @Test("browser_open: 双开关/allowlist/截图与摘要/错误映射")
    func toolFlow() async throws {
        let ws = try browserWorkspace(browserConfigJSON(["example.com"]))
        defer { try? FileManager.default.removeItem(at: ws) }
        let artifacts = ws.appendingPathComponent("artifacts", isDirectory: true)
        let recorder = BrowserMockRecorder()
        let tool = BrowserOpenTool(
            workspace: ws, globallyEnabled: true,
            driver: MockBrowserDriver(recorder: recorder, blocked: ["https://evil.test/x (域名不在 allowlist)"]),
            artifactsRoot: artifacts
        )
        let result = try await tool.run(arguments: ["url": AnyCodable("https://example.com/hello")])
        #expect(recorder.urls.map(\.absoluteString) == ["https://example.com/hello"])
        #expect(result.text.contains("Browser: Mock Page"))
        #expect(result.text.contains("URL: https://example.com/hello"))
        #expect(result.text.contains("hello from mock browser"))
        #expect(result.text.contains("Blocked requests: 1"))
        let screenshot = try #require(recorder.pages.first?.screenshotPath)
        #expect(FileManager.default.fileExists(atPath: screenshot))
        #expect(result.text.contains(screenshot))

        // 全局开关关闭
        let disabledGlobal = BrowserOpenTool(workspace: ws, globallyEnabled: false, driver: MockBrowserDriver(recorder: recorder), artifactsRoot: artifacts)
        await #expect(throws: ToolError.self) { _ = try await disabledGlobal.run(arguments: ["url": AnyCodable("https://example.com/")]) }
        // 工作区配置关闭/缺失
        let wsDisabled = try browserWorkspace(browserConfigJSON(["example.com"], enabled: false))
        defer { try? FileManager.default.removeItem(at: wsDisabled) }
        let disabledWorkspace = BrowserOpenTool(workspace: wsDisabled, globallyEnabled: true, driver: MockBrowserDriver(recorder: recorder), artifactsRoot: artifacts)
        await #expect(throws: ToolError.self) { _ = try await disabledWorkspace.run(arguments: ["url": AnyCodable("https://example.com/")]) }
        // 不在 allowlist
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: ["url": AnyCodable("https://evil.test/")]) }
        // 私网/凭据/非法 URL
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: ["url": AnyCodable("http://127.0.0.1/")]) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: ["url": AnyCodable("https://user:pass@example.com/")]) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: ["url": AnyCodable("file:///etc/passwd")]) }
        await #expect(throws: ToolError.self) { _ = try await tool.run(arguments: ["url": AnyCodable("")]) }
        // driver 错误
        let failing = BrowserOpenTool(workspace: ws, globallyEnabled: true, driver: MockBrowserDriver(recorder: recorder, error: .chromeUnavailable("/x")), artifactsRoot: artifacts)
        await #expect(throws: ToolError.self) { _ = try await failing.run(arguments: ["url": AnyCodable("https://example.com/")]) }

        #expect(WorkMode.full.allows(tool: "browser_open"))
        #expect(!WorkMode.chat.allows(tool: "browser_open"))
        #expect(!WorkMode.sandbox.allows(tool: "browser_open"))
        #expect(WorkMode.requiresExecutionApproval(for: "browser_open"))
        #expect(!WorkMode.gatewayReadOnlyTools.contains("browser_open"))
        let specs = [ToolSpec(name: "browser_open", description: "b"), ToolSpec(name: "read_file", description: "r")]
        let selected = ToolSelector.select(specs: specs, query: "用浏览器打开网页截图", mode: .full).map(\.name)
        #expect(selected.contains("browser_open"))
    }

    @Test("EgressGuard: 浏览器每次动作都强制新鲜审批, 并 taint 后续联网")
    func egressGuardBrowser() async throws {
        #expect(EgressGuard.alwaysRequiresFreshApproval(tool: "browser_open"))
        #expect(EgressGuard.requiresFreshApproval(tainted: false, tool: "browser_open"))
        #expect(!EgressGuard.requiresFreshApproval(tainted: false, tool: "http_get"))
        #expect(EgressGuard.isOutboundUntrustedTool("browser_open"))

        let log = BrowserApprovalLog()
        var config = AppConfig.default
        config.agent.workMode = .full
        let fake: [any Tool] = [
            BrowserFakeTool(name: "browser_open", payload: "UNTRUSTED_BROWSER_TEXT"),
            BrowserFakeTool(name: "http_get", payload: "HTTP_TEXT"),
        ]
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "browser_open", arguments: #"{"url":"https://example.com/"}"#)]),
                LLMResponse(content: "", toolCalls: [ToolCall(name: "browser_open", arguments: #"{"url":"https://example.com/2"}"#)]),
                LLMResponse(content: "", toolCalls: [ToolCall(name: "http_get", arguments: #"{"url":"https://example.com/api"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config,
            approvalHandler: { request in log.record(request); return .once },
            toolsOverride: fake
        )
        let result = try await fixture.loop.invoke(message: "打开网页并继续")
        #expect(result.reply == "完成")
        #expect(log.requests.count == 3)
        #expect(log.requests[0].forcePrompt)
        #expect(log.requests[0].detail.contains("[browser policy]"))
        #expect(log.requests[1].forcePrompt)
        #expect(log.requests[2].forcePrompt)
        #expect(log.requests[2].detail.contains("[taint guard]"))

        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approvals = events.filter { $0.kind == .approval }
        #expect(approvals.count == 3)
        #expect(approvals[0].metadata["policy"] == "browser_each_action")
        #expect(approvals[2].metadata["policy"] == "taint")
    }

    @Test(
        "真实 Chrome: 打开 example.com 返回 DOM 摘要与截图",
        .enabled(if: ProcessInfo.processInfo.environment["HIVE_BROWSER_LIVE"] == "1")
    )
    func liveChromeOpen() async throws {
        let ws = try browserWorkspace(browserConfigJSON(["example.com"]))
        defer { try? FileManager.default.removeItem(at: ws) }
        let artifacts = ws.appendingPathComponent("artifacts", isDirectory: true)
        let tool = BrowserOpenTool(workspace: ws, globallyEnabled: true, artifactsRoot: artifacts)
        let result = try await tool.run(arguments: ["url": AnyCodable("https://example.com/")])
        print("BROWSER_LIVE_RESULT: \(result.text.prefix(400))")
        #expect(result.text.contains("Example Domain"))
        #expect(result.text.contains("https://example.com/"))
        let marker = "Screenshot: "
        let line = result.text.split(separator: "\n").first { $0.hasPrefix(marker) }.map(String.init) ?? ""
        let path = String(line.dropFirst(marker.count))
        #expect(!path.isEmpty && path != "(未生成)")
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(data.count > 1_000)
        #expect(Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
    }
}

private struct BrowserFakeTool: Tool {
    let name: String
    let payload: String
    var spec: ToolSpec { ToolSpec(name: name, description: "fake") }
    init(name: String, payload: String) { self.name = name; self.payload = payload }
    func run(arguments: [String: AnyCodable]) async throws -> ToolResult { ToolResult(text: payload) }
}

private final class BrowserApprovalLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ApprovalRequest] = []
    var requests: [ApprovalRequest] { lock.lock(); defer { lock.unlock() }; return _requests }
    func record(_ request: ApprovalRequest) { lock.lock(); _requests.append(request); lock.unlock() }
}
