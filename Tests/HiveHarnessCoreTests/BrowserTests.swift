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

private final class InteractRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _steps: [BrowserStep] = []
    private var _urls: [URL] = []
    func record(url: URL, steps: [BrowserStep]) { lock.lock(); _urls.append(url); _steps.append(contentsOf: steps); lock.unlock() }
    var steps: [BrowserStep] { lock.lock(); defer { lock.unlock() }; return _steps }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }
}

private struct MockInteractDriver: BrowserDriver {
    let recorder: InteractRecorder
    let error: BrowserError?
    func open(url: URL, policy: BrowserPolicy, configuration: BrowserConfiguration, artifactsDirectory: URL) async throws -> BrowserPage {
        try await interact(url: url, policy: policy, configuration: configuration, artifactsDirectory: artifactsDirectory, steps: [])
    }
    func interact(url: URL, policy: BrowserPolicy, configuration: BrowserConfiguration, artifactsDirectory: URL, steps: [BrowserStep]) async throws -> BrowserPage {
        if let error { throw error }
        try FileManager.default.createDirectory(at: artifactsDirectory, withIntermediateDirectories: true)
        let shot = artifactsDirectory.appendingPathComponent("screenshot.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: shot)
        recorder.record(url: url, steps: steps)
        return BrowserPage(
            finalURL: URL(string: "https://example.com/after")!, title: "Interacted Page",
            text: "result text", screenshotPath: shot.path,
            blockedRequests: ["https://evil.test/a (blocked)"]
        )
    }
}

@Suite("N8b 浏览器交互", .serialized)
struct BrowserInteractTests {
    @Test("步骤校验: click/type/press/wait/scroll; 摘要不含输入文本; 非法拒绝")
    func stepValidation() throws {
        let steps: [BrowserStep] = [
            BrowserStep(type: "type", selector: "input[name=pw]", text: "super-secret", clear: true),
            BrowserStep(type: "click", selector: "button.submit"),
            BrowserStep(type: "press", key: "Enter"),
            BrowserStep(type: "wait", ms: 300),
            BrowserStep(type: "scroll", direction: "down", amount: 700),
        ]
        let summaries = try BrowserStepValidator.validate(steps)
        #expect(summaries.count == 5)
        #expect(summaries[0] == "type input[name=pw] (12 chars)")
        #expect(summaries[1] == "click button.submit")
        #expect(summaries[2] == "press Enter")
        #expect(summaries[3] == "wait 300ms")
        #expect(summaries[4] == "scroll down 700")
        #expect(!summaries.joined().contains("super-secret"))

        let invalid: [[BrowserStep]] = [
            [],
            Array(repeating: BrowserStep(type: "wait", ms: 10), count: 13),
            [BrowserStep(type: "click")],
            [BrowserStep(type: "click", selector: String(repeating: "a", count: 301))],
            [BrowserStep(type: "type", selector: "#x", text: String(repeating: "a", count: 4_001))],
            [BrowserStep(type: "press", key: "F12")],
            [BrowserStep(type: "wait", ms: 6_000)],
            [BrowserStep(type: "scroll", direction: "left")],
            [BrowserStep(type: "scroll", amount: 9_999)],
            [BrowserStep(type: "eval", selector: "1")],
        ]
        for bad in invalid {
            #expect(throws: BrowserStepError.self) {
                _ = try BrowserStepValidator.validate(bad)
            }
        }
    }

    @Test("browser_interact: 多步执行/摘要脱敏/双开关与 allowlist/错误映射")
    func interactTool() async throws {
        let ws = try browserWorkspace(browserConfigJSON(["example.com"]))
        defer { try? FileManager.default.removeItem(at: ws) }
        let artifacts = ws.appendingPathComponent("artifacts", isDirectory: true)
        let recorder = InteractRecorder()
        let tool = BrowserInteractTool(
            workspace: ws, globallyEnabled: true,
            driver: MockInteractDriver(recorder: recorder, error: nil), artifactsRoot: artifacts
        )
        let rawSteps: [[String: Any]] = [
            ["type": "type", "selector": "input[name=password]", "text": "p@ssw0rd", "clear": true],
            ["type": "click", "selector": "button.submit"],
            ["type": "press", "key": "Enter"],
            ["type": "wait", "ms": 100],
            ["type": "scroll", "direction": "down", "amount": 300],
        ]
        let result = try await tool.run(arguments: [
            "url": AnyCodable("https://example.com/login"),
            "steps": AnyCodable(rawSteps),
        ])
        #expect(recorder.urls.map(\.absoluteString) == ["https://example.com/login"])
        #expect(recorder.steps.map(\.type) == ["type", "click", "press", "wait", "scroll"])
        #expect(result.text.contains("Browser: Interacted Page"))
        #expect(result.text.contains("URL: https://example.com/after"))
        #expect(result.text.contains("Steps: 5/5"))
        #expect(result.text.contains("type input[name=password] (8 chars)"))
        #expect(result.text.contains("click button.submit"))
        #expect(result.text.contains("result text"))
        #expect(!result.text.contains("p@ssw0rd"), "typed text must not be echoed in summary")
        #expect(result.text.contains("Blocked requests: 1"))

        // 非法 steps
        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["url": AnyCodable("https://example.com/"), "steps": AnyCodable([["type": "press", "key": "F12"]])])
        }
        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["url": AnyCodable("https://example.com/"), "steps": AnyCodable([])])
        }
        // 非 allowlist / 全局关闭
        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["url": AnyCodable("https://evil.test/"), "steps": AnyCodable(rawSteps)])
        }
        let disabled = BrowserInteractTool(workspace: ws, globallyEnabled: false, driver: MockInteractDriver(recorder: recorder, error: nil), artifactsRoot: artifacts)
        await #expect(throws: ToolError.self) {
            _ = try await disabled.run(arguments: ["url": AnyCodable("https://example.com/"), "steps": AnyCodable(rawSteps)])
        }
        // driver 错误
        let failing = BrowserInteractTool(workspace: ws, globallyEnabled: true, driver: MockInteractDriver(recorder: recorder, error: .actionFailed("步骤 1 click 失败: selector not found")), artifactsRoot: artifacts)
        await #expect(throws: ToolError.self) {
            _ = try await failing.run(arguments: ["url": AnyCodable("https://example.com/"), "steps": AnyCodable(rawSteps)])
        }

        #expect(WorkMode.full.allows(tool: "browser_interact"))
        #expect(!WorkMode.sandbox.allows(tool: "browser_interact"))
        #expect(WorkMode.requiresExecutionApproval(for: "browser_interact"))
        #expect(EgressGuard.alwaysRequiresFreshApproval(tool: "browser_interact"))
        let specs = [ToolSpec(name: "browser_interact", description: "b"), ToolSpec(name: "read_file", description: "r")]
        #expect(ToolSelector.select(specs: specs, query: "用浏览器输入并点击", mode: .full).map(\.name).contains("browser_interact"))
    }

    @Test("AgentLoop: browser_interact 逐动作审批且审批 detail 隐藏输入文本")
    func approvalRedaction() async throws {
        var config = AppConfig.default
        config.agent.workMode = .full
        let log = BrowserApprovalLog()
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(
                    name: "browser_interact",
                    arguments: ##"{"url":"https://example.com/login","steps":[{"type":"type","selector":"#pw","text":"secret123"},{"type":"click","selector":"#go"}]}"##
                )]),
                LLMResponse(content: "完成"),
            ],
            config: config,
            approvalHandler: { request in log.record(request); return .once },
            toolsOverride: [BrowserFakeTool(name: "browser_interact", payload: "done")]
        )
        let result = try await fixture.loop.invoke(message: "用浏览器输入并点击")
        #expect(result.reply == "完成")
        #expect(log.requests.count == 1)
        let request = try #require(log.requests.first)
        #expect(request.forcePrompt)
        #expect(request.detail.contains("[browser policy]"))
        #expect(request.detail.contains("*** (9 chars)"))
        #expect(!request.detail.contains("secret123"), "approval detail must not leak typed text")
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approval = try #require(events.first { $0.kind == .approval })
        #expect(approval.metadata["policy"] == "browser_each_action")
    }

    @Test(
        "真实 Chrome 交互: httpbin 表单 type/click/submit",
        .enabled(if: ProcessInfo.processInfo.environment["HIVE_BROWSER_LIVE"] == "1")
    )
    func liveInteract() async throws {
        let ws = try browserWorkspace(browserConfigJSON(["httpbin.org"]))
        defer { try? FileManager.default.removeItem(at: ws) }
        let artifacts = ws.appendingPathComponent("artifacts", isDirectory: true)
        let tool = BrowserInteractTool(workspace: ws, globallyEnabled: true, artifactsRoot: artifacts)
        let steps: [[String: Any]] = [
            ["type": "type", "selector": "input[name=\"custname\"]", "text": "HIVE Browser", "clear": true],
            ["type": "click", "selector": "input[name=\"size\"][value=\"medium\"]"],
            ["type": "click", "selector": "button"],
            ["type": "wait", "ms": 1000],
        ]
        let result = try await tool.run(arguments: [
            "url": AnyCodable("https://httpbin.org/forms/post"),
            "steps": AnyCodable(steps),
        ])
        print("BROWSER_INTERACT_LIVE_RESULT: \(result.text.prefix(600))")
        #expect(result.text.contains("Steps: 4/4"))
        #expect(result.text.contains("https://httpbin.org/post"))
        #expect(result.text.contains("HIVE Browser"))
        let marker = "Screenshot: "
        let line = result.text.split(separator: "\n").first { $0.hasPrefix(marker) }.map(String.init) ?? ""
        let path = String(line.dropFirst(marker.count))
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        #expect(Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
    }
}
