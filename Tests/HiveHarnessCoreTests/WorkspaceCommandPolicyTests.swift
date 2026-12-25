import Foundation
@testable import HiveHarnessCore
import Testing

private struct CommandTestHome {
    let root: URL
    let home: URL
    let workspace: URL

    init() throws {
        // 测试 fixture 放在 /Users/Shared(不在 TMPDIR 内),以便验证"工作区外写入被拒";
        // 生产环境允许 TMPDIR 写入,是构建工具的临时文件需求。
        root = URL(fileURLWithPath: "/Users/Shared", isDirectory: true)
            .appendingPathComponent("hive-cmd-test-\(UUID().uuidString)", isDirectory: true)
        home = root.appendingPathComponent("home", isDirectory: true)
        workspace = home.appendingPathComponent("workspace", isDirectory: true)
        for dir in [home, workspace, home.appendingPathComponent(".ssh"), home.appendingPathComponent("Documents"), home.appendingPathComponent("Library/Caches")] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try "TOP_SECRET_HIVE_SANDBOX_PROBE".write(
            to: home.appendingPathComponent(".ssh/probe.txt"),
            atomically: true,
            encoding: .utf8
        )
        try "workspace-content".write(
            to: workspace.appendingPathComponent("readme.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}

private func commandPolicy(
    allow: [String],
    deny: [String] = ["rm"],
    allowNetwork: Bool = false,
    defaultTimeout: Int = 2,
    maxTimeout: Int = 10
) -> WorkspaceCommandPolicy {
    WorkspaceCommandPolicy(
        allowCommands: allow,
        denyCommands: deny,
        allowNetwork: allowNetwork,
        defaultTimeoutSeconds: defaultTimeout,
        maxTimeoutSeconds: maxTimeout
    )
}

@Suite("工作区命令沙箱（N1）", .serialized)
struct WorkspaceCommandPolicyTests {
    @Test("策略: 白名单前缀/deny 优先/元字符/未知命令需审批")
    func evaluate() {
        let policy = WorkspaceCommandPolicy(
            allowCommands: ["swift test", "git status", "git"],
            denyCommands: WorkspaceCommandPolicy.defaultDenyCommands,
            allowNetwork: false
        )
        if case .allow(let pattern) = policy.evaluate("swift test --filter FooTests") {
            #expect(pattern == "swift test")
        } else {
            Issue.record("swift test --filter should be allowed")
        }
        #expect(policy.evaluate("swift build") == .requiresApproval(reason: "命令不在 .hive/policy.json 的 allowCommands 白名单;可加入白名单,或本次审批后运行"))
        #expect(policy.evaluate("swift test; rm -rf /") == .deny(reason: "策略模式只允许单一简单命令,禁止 shell 操作符/重定向「;」;如需管道/重定向请切到完全控制模式用 shell"))
        #expect(policy.evaluate("echo hi > out.txt").isDeny)
        #expect(policy.evaluate("echo `whoami`").isDeny)
        #expect(policy.evaluate("git push origin main").isDeny)
        #expect(policy.evaluate("rm -rf /").isDeny)
        if case .allow = policy.evaluate("git status") {} else { Issue.record("git status allow") }
        if case .allow = policy.evaluate("git diff --stat") {} else { Issue.record("git diff allow") }
        if case .requiresApproval = policy.evaluate("echoes hi") {} else { Issue.record("must not substring-match allow") }
        #expect(WorkspaceCommandPolicy.normalizedForMatch("  swift   test\t--filter X  ") == "swift test --filter X")
    }

    @Test("缺省策略与 .hive/policy.json 覆盖/错误 fail-closed")
    func loading() throws {
        let fixture = try CommandTestHome()
        defer { fixture.cleanup() }
        let defaultPolicy = try WorkspaceCommandPolicy.load(workspace: fixture.workspace)
        #expect(defaultPolicy == .default)
        #expect(defaultPolicy.allowNetwork == false)
        #expect(defaultPolicy.allowCommands.contains("swift test"))
        #expect(defaultPolicy.denyCommands.contains("rm"))
        #expect(defaultPolicy.maxTimeoutSeconds == 300)

        let hive = fixture.workspace.appendingPathComponent(".hive", isDirectory: true)
        try FileManager.default.createDirectory(at: hive, withIntermediateDirectories: true)
        let policyFile = hive.appendingPathComponent("policy.json")
        try #"{"allowCommands":["echo","printf"],"allowNetwork":true,"defaultTimeoutSeconds":5,"maxTimeoutSeconds":20}"#.write(to: policyFile, atomically: true, encoding: .utf8)
        let custom = try WorkspaceCommandPolicy.load(workspace: fixture.workspace)
        #expect(custom.allowCommands == ["echo", "printf"])
        #expect(custom.denyCommands == WorkspaceCommandPolicy.defaultDenyCommands)
        #expect(custom.allowNetwork)
        #expect(custom.defaultTimeoutSeconds == 5)
        #expect(custom.maxTimeoutSeconds == 20)

        try "{not-json".write(to: policyFile, atomically: true, encoding: .utf8)
        #expect(throws: ToolError.self) {
            _ = try WorkspaceCommandPolicy.load(workspace: fixture.workspace)
        }
        try #"{"version":2}"#.write(to: policyFile, atomically: true, encoding: .utf8)
        #expect(throws: ToolError.self) {
            _ = try WorkspaceCommandPolicy.load(workspace: fixture.workspace)
        }
    }

    @Test("Seatbelt 实际执行: echo / 工作区读写 / 禁网 / 越界写 / 敏感读取")
    func sandboxActual() async throws {
        let fixture = try CommandTestHome()
        defer { fixture.cleanup() }
        let policy = commandPolicy(allow: ["echo", "cat", "touch", "curl", "pwd"], deny: ["rm"])
        let tool = RunCommandTool(workspace: fixture.workspace, policy: policy, homeDirectory: fixture.home)

        let echo = try await tool.run(arguments: ["command": AnyCodable("echo sandbox-ok")])
        #expect(!echo.isError)
        #expect(echo.text.contains("exit 0"))
        #expect(echo.text.contains("sandbox: seatbelt"))
        #expect(echo.text.contains("network: denied"))
        #expect(echo.text.contains("sandbox-ok"))

        // 工作区内读正常
        let cat = try await tool.run(arguments: ["command": AnyCodable("cat readme.txt")])
        #expect(!cat.isError)
        #expect(cat.text.contains("workspace-content"))

        // 越界写(非工作区)被 Seatbelt 拒绝
        let outside = fixture.home.appendingPathComponent("Documents/escape.txt")
        let touch = try await tool.run(arguments: ["command": AnyCodable("touch \(outside.path)")])
        #expect(touch.isError)
        #expect(!FileManager.default.fileExists(atPath: outside.path))
        #expect(touch.text.contains("exit 1") || touch.text.contains("exit 2"))

        // 敏感读取(模拟 home/.ssh)被拒绝,输出绝不泄露内容
        let secret = try await tool.run(arguments: ["command": AnyCodable("cat \(fixture.home.path)/.ssh/probe.txt")])
        #expect(secret.isError)
        #expect(!secret.text.contains("TOP_SECRET_HIVE_SANDBOX_PROBE"))

        // 网络默认关闭,即使 curl 在白名单中
        let curl = try await tool.run(arguments: ["command": AnyCodable("curl -sS --max-time 2 http://127.0.0.1:11434/api/version")])
        #expect(curl.isError)
        #expect(!curl.text.contains("\"version\""))
    }

    @Test("Seatbelt 超时终止并返回 timedOut")
    func timeout() async throws {
        let fixture = try CommandTestHome()
        defer { fixture.cleanup() }
        let tool = RunCommandTool(
            workspace: fixture.workspace,
            policy: commandPolicy(allow: ["sleep"]),
            homeDirectory: fixture.home
        )
        let result = try await tool.run(arguments: [
            "command": AnyCodable("sleep 5"),
            "timeout_seconds": AnyCodable(1),
        ])
        #expect(result.isError)
        #expect(result.text.contains("timeout after 1s"))
        #expect(result.text.contains("exit -1"))
    }

    @Test("策略拦截 shell 元字符;未知命令走审批并可拒绝/放行")
    func policyAndApproval() async throws {
        let fixture = try CommandTestHome()
        defer { fixture.cleanup() }
        let policy = commandPolicy(allow: ["echo"])
        let tool = RunCommandTool(workspace: fixture.workspace, policy: policy, homeDirectory: fixture.home)

        for command in ["echo hi; pwd", "echo hi && pwd", "echo hi | cat", "echo hi > escaped.txt", "echo $(pwd)"] {
            await #expect(throws: ToolError.self) {
                _ = try await tool.run(arguments: ["command": AnyCodable(command)])
            }
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.workspace.appendingPathComponent("escaped.txt").path))
        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["command": AnyCodable("rm -rf /")])
        }

        // 无审批处理器:未知命令拒绝
        let denied = RunCommandTool(workspace: fixture.workspace, policy: policy, homeDirectory: fixture.home)
        await #expect(throws: ToolError.self) {
            _ = try await denied.run(arguments: ["command": AnyCodable("pwd")])
        }

        // 有审批:拒绝
        let rejectProbe = CommandApprovalProbe(decisions: [.reject])
        let rejectTool = RunCommandTool(workspace: fixture.workspace, policy: policy, approval: rejectProbe.handler, homeDirectory: fixture.home)
        await #expect(throws: ToolError.self) {
            _ = try await rejectTool.run(arguments: ["command": AnyCodable("pwd")])
        }
        #expect(rejectProbe.requests.count == 1)
        #expect(rejectProbe.requests.first?.kind == .toolExecution)
        #expect(rejectProbe.requests.first?.subject?.hasPrefix("run_command:") == true)
        #expect(rejectProbe.requests.first?.detail.contains("不在 .hive/policy.json") == true)

        // 审批放行
        let allowProbe = CommandApprovalProbe(decisions: [.once])
        let allowTool = RunCommandTool(workspace: fixture.workspace, policy: policy, approval: allowProbe.handler, homeDirectory: fixture.home)
        let allowed = try await allowTool.run(arguments: ["command": AnyCodable("pwd")])
        #expect(!allowed.isError)
        #expect(allowed.text.contains(WorkspaceCommandSandbox.realPath(fixture.workspace.path)))
        #expect(allowProbe.requests.count == 1)

        // 白名单自动执行不触发审批
        let autoProbe = CommandApprovalProbe(decisions: [.reject])
        let autoTool = RunCommandTool(workspace: fixture.workspace, policy: policy, approval: autoProbe.handler, homeDirectory: fixture.home)
        let auto = try await autoTool.run(arguments: ["command": AnyCodable("echo auto-ok")])
        #expect(!auto.isError)
        #expect(autoProbe.requests.isEmpty)
    }

    @Test("AgentLoop sandbox: run_command 自动执行白名单命令并写入运行台账")
    func agentLoopRunCommand() async throws {
        let fixture = try makeAgentFixture(responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "run_command", arguments: #"{"command":"echo agent-sandbox-ok"}"#)]),
            LLMResponse(content: "测试通过"),
        ])
        let result = try await fixture.loop.invoke(message: "运行测试并修复")
        #expect(result.reply == "测试通过")
        #expect(result.trace.first?.tool == "run_command")
        #expect(result.trace.first?.result.contains("agent-sandbox-ok") == true)
        let runs = try fixture.store.listRuns(persona: "assistant", limit: 5)
        #expect(runs.first?.status == .completed)
        #expect(runs.first?.events.contains { $0.kind == .tool && $0.title == "run_command" && $0.ok == true } == true)
    }

    @Test("AgentLoop sandbox: 策略拒绝命令时记 tool ok=false 且不执行")
    func agentLoopDeniedCommand() async throws {
        let fixture = try makeAgentFixture(responses: [
            LLMResponse(content: "", toolCalls: [ToolCall(name: "run_command", arguments: #"{"command":"rm -rf /tmp/hive-n1-should-not-run"}"#)]),
            LLMResponse(content: "命令被拒绝"),
        ])
        let result = try await fixture.loop.invoke(message: "运行测试")
        #expect(result.trace.first?.tool == "run_command")
        #expect(result.trace.first?.result.contains("策略拒绝") == true)
        let toolEvent = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events.first {
            $0.kind == .tool && $0.title == "run_command"
        }
        #expect(toolEvent?.ok == false)
        #expect(!FileManager.default.fileExists(atPath: "/tmp/hive-n1-should-not-run"))
    }

    @Test("AgentLoop sandbox: 非白名单命令触发审批并写入 approval 事件")
    func agentLoopApprovalAudit() async throws {
        let log = CommandRequestLog()
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "run_command", arguments: #"{"command":"whoami"}"#)]),
                LLMResponse(content: "完成"),
            ],
            approvalHandler: { request in
                log.record(request)
                return .once
            }
        )
        let result = try await fixture.loop.invoke(message: "运行测试")
        #expect(result.trace.first?.tool == "run_command")
        #expect(result.trace.first?.result.contains("exit 0") == true)
        #expect(log.requests.count == 1)
        #expect(log.requests.first?.kind == .toolExecution)
        #expect(log.requests.first?.subject == "run_command:whoami")
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approval = events.first { $0.kind == .approval && $0.title == "run_command" }
        #expect(approval?.ok == true)
        #expect(approval?.metadata["decision"] == "once")
    }

    @Test("SwiftPM 命令自动关闭内层 sandbox,避免嵌套 Seatbelt 拒绝")
    func swiftPMEffectiveCommand() {
        #expect(RunCommandTool.effectiveCommand("swift test") == "swift test --disable-sandbox")
        #expect(RunCommandTool.effectiveCommand("swift test --filter Foo") == "swift test --disable-sandbox --filter Foo")
        #expect(RunCommandTool.effectiveCommand("swift build") == "swift build --disable-sandbox")
        #expect(RunCommandTool.effectiveCommand("swift test --disable-sandbox --filter Foo") == "swift test --disable-sandbox --filter Foo")
        #expect(RunCommandTool.effectiveCommand("echo swift test") == "echo swift test")
        #expect(RunCommandTool.effectiveCommand("swift --version") == "swift --version")
    }

    @Test("环境变量清洗/策略 profile: 不继承 API Key; allowNetwork 才放行网络")
    func environmentAndProfile() {
        let home = URL(fileURLWithPath: "/tmp/hive-env-home")
        let workspace = home.appendingPathComponent("workspace")
        let sandbox = WorkspaceCommandSandbox(
            workspace: workspace,
            policy: WorkspaceCommandPolicy(allowCommands: ["echo"]),
            homeDirectory: home
        )
        let env = sandbox.environment(base: [
            "PATH": "/usr/bin",
            "HOME": "/Users/someone",
            "OPENAI_API_KEY": "sk-test-should-not-leak",
            "AWS_SECRET_ACCESS_KEY": "secret",
            "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer",
        ])
        #expect(env["HOME"] == home.path)
        #expect(env["OPENAI_API_KEY"] == nil)
        #expect(env["AWS_SECRET_ACCESS_KEY"] == nil)
        #expect(env["DEVELOPER_DIR"] == "/Applications/Xcode.app/Contents/Developer")
        let profile = sandbox.profile()
        #expect(profile.contains("(deny default)"))
        #expect(profile.contains("(allow file-read*)"))
        #expect(profile.contains("(deny file-read*"))
        #expect(profile.contains("(deny file-read-metadata"))
        #expect(!profile.contains("(allow network*)"))
        let networkAllowed = WorkspaceCommandSandbox(
            workspace: workspace,
            policy: WorkspaceCommandPolicy(allowCommands: ["echo"], allowNetwork: true),
            homeDirectory: home
        ).profile()
        #expect(networkAllowed.contains("(allow network*)"))
    }
}

private final class CommandApprovalProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ApprovalRequest] = []
    private var decisions: [ApprovalDecision]
    private let onRequest: (@Sendable () -> Void)?

    init(decisions: [ApprovalDecision], onRequest: (@Sendable () -> Void)? = nil) {
        self.decisions = decisions
        self.onRequest = onRequest
    }

    var requests: [ApprovalRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _requests
    }

    var handler: ApprovalHandler {
        { [self] request in
            self.record(request)
        }
    }

    private func record(_ request: ApprovalRequest) -> ApprovalDecision {
        lock.lock()
        _requests.append(request)
        let decision = decisions.isEmpty ? ApprovalDecision.reject : decisions.removeFirst()
        lock.unlock()
        onRequest?()
        return decision
    }
}

private extension CommandPolicyDecision {
    var isDeny: Bool {
        if case .deny = self { return true }
        return false
    }
}

private final class CommandRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ApprovalRequest] = []
    var requests: [ApprovalRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _requests
    }
    func record(_ request: ApprovalRequest) {
        lock.lock()
        _requests.append(request)
        lock.unlock()
    }
}
