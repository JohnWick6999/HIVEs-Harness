import Foundation
@testable import HiveHarnessCore
import Testing

private func runGit(_ root: URL, _ args: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", root.path] + args
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

private struct GitFixture {
    let root: URL
    let bare: URL
    let service: GitWorkflowService

    init() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-git-test-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("repo", isDirectory: true)
        bare = base.appendingPathComponent("remote.git", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try runGit(root, ["init", "-q"])
        _ = try runGit(root, ["config", "user.email", "hive-test@example.invalid"])
        _ = try runGit(root, ["config", "user.name", "HIVE Test"])
        try "hello".write(to: root.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        _ = try runGit(root, ["add", "README.md"])
        _ = try runGit(root, ["commit", "-q", "-m", "init"])
        _ = try runGit(root, ["init", "--bare", "-q", bare.path])
        _ = try runGit(root, ["remote", "add", "origin", bare.path])
        service = GitWorkflowService(root: root)
    }

    func write(_ relative: String, _ content: String) throws {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    func cleanup() { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
}

private final class GitApprovalProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [ApprovalRequest] = []
    private var decisions: [ApprovalDecision]

    init(_ decisions: [ApprovalDecision]) { self.decisions = decisions }

    var requests: [ApprovalRequest] {
        lock.lock(); defer { lock.unlock() }; return _requests
    }

    var handler: ApprovalHandler {
        { [self] request in self.record(request) }
    }

    private func record(_ request: ApprovalRequest) -> ApprovalDecision {
        lock.lock()
        _requests.append(request)
        let decision = decisions.isEmpty ? .reject : decisions.removeFirst()
        lock.unlock()
        return decision
    }
}

@Suite("Git/PR 工作流（N4）", .serialized)
struct GitWorkflowTests {
    @Test("branch / status / stage / commit / review 本地闭环")
    func localWorkflow() throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        let service = fixture.service

        #expect(try service.status().isRepository)
        #expect(try service.currentBranch() == "main" || service.currentBranch() == "master")
        let branch = try service.createOrSwitchBranch("feature/n4")
        #expect(branch.contains("feature/n4"))
        #expect(try service.currentBranch() == "feature/n4")
        #expect(try service.branches().contains("feature/n4"))

        try fixture.write("note.txt", "N4 content")
        let status = try service.status()
        #expect(status.changedFiles.contains("note.txt"))
        #expect(try service.reviewSummary().contains("note.txt"))

        let staged = try service.stage(paths: ["note.txt"])
        #expect(staged.contains("note.txt"))
        let commit = try service.commit(message: "feat: add n4 note")
        #expect(!commit.hash.isEmpty)
        #expect(commit.branch == "feature/n4")
        #expect(try service.status().statusShort.isEmpty)

        let diff = try service.diff()
        #expect(diff.contains("diff") || diff.contains("没有"))
        #expect(try service.reviewSummary().contains("feature/n4"))
    }

    @Test("参数校验: 拒绝非法分支/remote/越界路径")
    func validation() throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        let service = fixture.service
        for bad in ["", "-x", "bad name", "a..b"] {
            #expect(throws: GitWorkflowError.self) {
                _ = try service.createOrSwitchBranch(bad)
            }
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.stage(paths: ["../escape.txt"])
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.stage(paths: ["/etc/passwd"])
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.commit(message: "   ")
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.push(remote: "bad remote", branch: "main")
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.push(remote: "nope", branch: "main")
        }
    }

    @Test("push 到本地 bare remote 并校验远端分支")
    func pushLocalRemote() throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        let service = fixture.service
        _ = try service.createOrSwitchBranch("feature/push")
        try fixture.write("a.txt", "push")
        _ = try service.stage()
        _ = try service.commit(message: "feat: push")
        let result = try service.push()
        #expect(result.branch == "feature/push")
        #expect(result.remote == "origin")
        let verify = Process()
        verify.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        verify.arguments = ["--git-dir", fixture.bare.path, "rev-parse", "--verify", "refs/heads/feature/push"]
        verify.standardOutput = Pipe()
        verify.standardError = Pipe()
        try verify.run()
        verify.waitUntilExit()
        #expect(verify.terminationStatus == 0)
    }

    @Test("PR 创建使用 gh 参数且不自动 push; 缺 gh 给可操作错误")
    func pullRequestWithMockGH() throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        _ = try fixture.service.createOrSwitchBranch("feature/pr")
        try fixture.write("pr.txt", "pr")
        _ = try fixture.service.stage()
        _ = try fixture.service.commit(message: "feat: pr")

        let script = fixture.root.appendingPathComponent("mock-gh.sh")
        let log = fixture.root.appendingPathComponent("gh-args.log")
        let scriptBody = """
        #!/bin/sh
        printf '%s\\n' "$@" > '\(log.path)'
        echo 'https://github.com/example/repo/pull/42'
        """
        try scriptBody.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let service = GitWorkflowService(root: fixture.root, ghPath: script.path)
        let good = PullRequestDraft(title: "N4 PR", body: "body", base: "main", head: "feature/pr")
        let result = try service.createPullRequest(good)
        #expect(result.url == "https://github.com/example/repo/pull/42")
        let args = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(args.prefix(2) == ["pr", "create"])
        #expect(args.contains("--base") && args.contains("main"))
        #expect(args.contains("--head") && args.contains("feature/pr"))
        #expect(args.contains("N4 PR"))
        #expect(args.contains("body"))

        #expect(throws: GitWorkflowError.self) {
            _ = try service.createPullRequest(PullRequestDraft(title: "", base: "main", head: "feature/pr"))
        }
        #expect(throws: GitWorkflowError.self) {
            _ = try service.createPullRequest(PullRequestDraft(title: "x", base: "feature/pr", head: "feature/pr"))
        }
        let noGH = GitWorkflowService(root: fixture.root, ghPath: "/nonexistent/gh")
        #expect(throws: GitWorkflowError.self) {
            _ = try noGH.createPullRequest(good)
        }
    }

    @Test("worktree 创建在 .hive/worktrees 且分支隔离")
    func worktree() throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        let message = try fixture.service.addWorktree(name: "feature/wt")
        let expected = URL(fileURLWithPath: GitWorkflowService.realPath(fixture.root.path))
            .appendingPathComponent(".hive/worktrees/feature-wt")
        #expect(message.contains(expected.path))
        #expect(FileManager.default.fileExists(atPath: expected.path))
        #expect(try fixture.service.branches().contains("feature/wt"))
    }

    @Test("git_workflow 工具: 只读免审批, 本地/远端变更需审批, 审批事件可审计")
    func toolApprovalAndAudit() async throws {
        let fixture = try GitFixture()
        defer { fixture.cleanup() }
        let probe = GitApprovalProbe([.once, .once, .once, .once])
        let tool = GitWorkflowTool(workspace: fixture.root, approval: probe.handler)

        let status = try await tool.run(arguments: ["action": AnyCodable("status")])
        #expect(status.text.contains("分支"))
        #expect(probe.requests.isEmpty)
        _ = try fixture.service.createOrSwitchBranch("feature/tool-pr")

        // 无审批处理器:变更被拒绝
        let denied = GitWorkflowTool(workspace: fixture.root, approval: nil)
        await #expect(throws: ToolError.self) {
            _ = try await denied.run(arguments: ["action": AnyCodable("branch"), "name": AnyCodable("feature/x")])
        }

        try fixture.write("tool.txt", "tool")
        let staged = try await tool.run(arguments: ["action": AnyCodable("stage")])
        #expect(staged.text.contains("暂存"))
        let committed = try await tool.run(arguments: ["action": AnyCodable("commit"), "message": AnyCodable("feat: tool commit")])
        #expect(committed.text.contains("feat: tool commit"))
        let pushed = try await tool.run(arguments: ["action": AnyCodable("push")])
        #expect(pushed.text.contains("已推送"))
        #expect(probe.requests.count == 3)
        let subjects = probe.requests.compactMap(\.subject)
        #expect(subjects.contains { $0.hasPrefix("git_workflow:stage:") })
        #expect(subjects.contains { $0.hasPrefix("git_workflow:commit:") })
        #expect(subjects.contains { $0.hasPrefix("git_workflow:push:") })

        // PR 工具同样强制审批,并输出 URL
        let script = fixture.root.appendingPathComponent("mock-gh-tool.sh")
        try "#!/bin/sh\necho 'https://github.com/example/repo/pull/7'\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let prProbe = GitApprovalProbe([.once])
        let prTool = GitWorkflowTool(
            workspace: fixture.root,
            service: GitWorkflowService(root: fixture.root, ghPath: script.path),
            approval: prProbe.handler
        )
        let pr = try await prTool.run(arguments: [
            "action": AnyCodable("pr"),
            "title": AnyCodable("N4 tool PR"),
            "body": AnyCodable("body"),
            "base": AnyCodable("main"),
        ])
        #expect(pr.text.contains("https://github.com/example/repo/pull/7"))
        #expect(prProbe.requests.count == 1)
        #expect(prProbe.requests.first?.subject?.hasPrefix("git_workflow:pr:") == true)
    }

    @Test("AgentLoop: git_workflow 审批写入 approval 事件, 提交真实生效")
    func agentLoopApprovalEvents() async throws {
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "git_workflow", arguments: #"{"action":"stage"}"#)]),
                LLMResponse(content: "", toolCalls: [ToolCall(name: "git_workflow", arguments: #"{"action":"commit","message":"feat: agent commit"}"#)]),
                LLMResponse(content: "已提交"),
            ],
            approvalHandler: { _ in .once }
        )
        _ = try runGit(fixture.workspace, ["init", "-q"])
        _ = try runGit(fixture.workspace, ["config", "user.email", "hive-test@example.invalid"])
        _ = try runGit(fixture.workspace, ["config", "user.name", "HIVE Test"])
        try "agent".write(to: fixture.workspace.appendingPathComponent("agent.txt"), atomically: true, encoding: .utf8)
        let result = try await fixture.loop.invoke(message: "把代码提交一下")
        #expect(result.reply == "已提交")
        #expect(result.trace.filter { $0.tool == "git_workflow" }.count == 2)
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approvals = events.filter { $0.kind == .approval && $0.title == "git_workflow" }
        #expect(approvals.count == 2)
        #expect(approvals.allSatisfy { $0.ok == true && $0.metadata["decision"] == "once" })
        let log = Process()
        log.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        log.arguments = ["-C", fixture.workspace.path, "log", "-1", "--format=%s"]
        let pipe = Pipe()
        log.standardOutput = pipe
        log.standardError = Pipe()
        try log.run()
        log.waitUntilExit()
        let message = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(message == "feat: agent commit")
    }
}
