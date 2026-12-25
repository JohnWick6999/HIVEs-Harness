import Foundation

/// N4: Git/PR 工作流工具。
/// - 只读: status / diff / branches / review 不需审批
/// - 本地变更: branch / stage / commit / worktree 需审批
/// - 远端: push / pr 始终需审批,从不 force push、不自动提交/推送
public struct GitWorkflowTool: Tool {
    public let name = "git_workflow"
    public let spec = ToolSpec(
        name: "git_workflow",
        description: """
        Inspect and manage Git in the workspace. Read-only (no approval): status, diff, branches, review. Local mutations (need approval): branch (create/switch), stage (-A or paths), commit (message), worktree. Remote/PR (always need explicit approval): push (never force), pr (creates via local `gh`, requires login; caller must push first). This tool runs Git/gh on the host after approval; it does not bypass sandbox policy for other commands.
        """,
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "action": [
                    "type": "string",
                    "enum": ["status", "diff", "branches", "review", "branch", "stage", "commit", "push", "pr", "worktree"],
                ],
                "name": ["type": "string", "description": "branch/worktree 的分支名"],
                "paths": ["type": "array", "items": ["type": "string"], "description": "stage 的可选相对路径;省略=全部"],
                "message": ["type": "string", "description": "commit message"],
                "title": ["type": "string", "description": "PR title"],
                "body": ["type": "string", "description": "PR body"],
                "base": ["type": "string", "description": "PR base 分支;省略自动检测 main/master"],
                "head": ["type": "string", "description": "PR head 分支;省略当前分支"],
                "branch": ["type": "string", "description": "push 的分支;省略当前分支"],
                "remote": ["type": "string", "description": "push/PR 的 remote;默认 origin"],
                "path": ["type": "string", "description": "worktree 路径;省略 .hive/worktrees/<branch>"],
            ]),
            "required": AnyCodable(["action"]),
        ]
    )

    private let workspace: URL
    private let service: GitWorkflowService
    private let approval: ApprovalHandler?

    public init(
        workspace: URL,
        service: GitWorkflowService? = nil,
        approval: ApprovalHandler? = nil
    ) {
        self.workspace = workspace
        self.service = service ?? GitWorkflowService(root: workspace)
        self.approval = approval
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let action = (arguments["action"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let repo = workspace.lastPathComponent
        switch action {
        case "status":
            let info = try service.status()
            guard info.isRepository else { return ToolResult(text: "git_workflow: 当前工作区不是 Git 仓库。") }
            let branch = info.branch ?? "(detached HEAD)"
            let changes = info.statusShort.isEmpty ? "(工作区干净)" : info.statusShort
            return ToolResult(text: "分支: \(branch)\n\n\(changes)")
        case "diff":
            return ToolResult(text: try service.diff())
        case "branches":
            let list = try service.branches()
            let current = try service.currentBranch()
            return ToolResult(text: list.isEmpty ? "(没有分支)" : list.map { $0 == current ? "* \($0)" : "  \($0)" }.joined(separator: "\n"))
        case "review":
            return ToolResult(text: try service.reviewSummary())
        case "branch":
            let name = string(arguments, "name") ?? string(arguments, "branch") ?? ""
            guard !name.isEmpty else { throw ToolError.invalidArguments("branch 需要 name(分支名)") }
            try await requireApproval("branch", detail: "创建/切换分支: \(name)", subject: "git_workflow:branch:\(repo):\(name)")
            let text = try service.createOrSwitchBranch(name)
            return ToolResult(text: text)
        case "stage":
            let paths = (arguments["paths"]?.value as? [Any] ?? []).compactMap { $0 as? String }
            try await requireApproval("stage", detail: paths.isEmpty ? "暂存全部变更 (git add -A)" : "暂存: \(paths.joined(separator: ", "))", subject: "git_workflow:stage:\(repo)")
            let text = try service.stage(paths: paths)
            return ToolResult(text: text)
        case "commit":
            let message = string(arguments, "message") ?? ""
            guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolError.invalidArguments("commit 需要 message")
            }
            try await requireApproval("commit", detail: "提交变更:\n\(message)", subject: "git_workflow:commit:\(repo)")
            let info = try service.commit(message: message)
            return ToolResult(text: "已提交 \(info.shortHash) 到 \(info.branch ?? "(detached)"):\n\(info.message)")
        case "push":
            let remote = string(arguments, "remote") ?? "origin"
            let rawBranch = string(arguments, "branch")
            let branch: String
            if let rawBranch, !rawBranch.isEmpty {
                branch = rawBranch
            } else {
                branch = try service.currentBranch() ?? ""
            }
            try await requireApproval("push", detail: "推送分支到远端(非强制):\nremote: \(remote)\nbranch: \(branch)", subject: "git_workflow:push:\(repo):\(remote):\(branch)")
            let result = try service.push(remote: remote, branch: branch.isEmpty ? nil : branch)
            return ToolResult(text: "已推送 \(result.branch) → \(result.remote)\n\(result.output)")
        case "pr":
            let rawHead = string(arguments, "head")
            let head: String
            if let rawHead, !rawHead.isEmpty {
                head = rawHead
            } else {
                head = try service.currentBranch() ?? ""
            }
            let rawBase = string(arguments, "base")
            let base: String
            if let rawBase, !rawBase.isEmpty {
                base = rawBase
            } else {
                base = try service.defaultBaseBranch()
            }
            let title = string(arguments, "title") ?? ""
            let body = string(arguments, "body") ?? ""
            let remote = string(arguments, "remote") ?? "origin"
            guard !head.isEmpty, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolError.invalidArguments("pr 需要 title,且当前分支/head 必须存在")
            }
            try await requireApproval("pr", detail: "创建 Pull Request:\n\(head) → \(base)\n\(title)\n\n\(body.prefix(500))", subject: "git_workflow:pr:\(repo):\(head):\(base)")
            let result = try service.createPullRequest(PullRequestDraft(
                title: title, body: body, base: base, head: head, remote: remote
            ))
            return ToolResult(text: result.url.map { "已创建 PR: \($0)" } ?? "PR 已创建:\n\(result.output)")
        case "worktree":
            let name = string(arguments, "name") ?? ""
            guard !name.isEmpty else { throw ToolError.invalidArguments("worktree 需要 name(分支名)") }
            let path = string(arguments, "path")
            try await requireApproval("worktree", detail: "创建 worktree 分支 \(name)\(path.map { " → \($0)" } ?? "")", subject: "git_workflow:worktree:\(repo):\(name)")
            return ToolResult(text: try service.addWorktree(name: name, path: path))
        default:
            throw ToolError.invalidArguments("git_workflow 不支持 action: \(action)(可用 status/diff/branches/review/branch/stage/commit/push/pr/worktree)")
        }
    }

    private func string(_ arguments: [String: AnyCodable], _ key: String) -> String? {
        guard let value = arguments[key]?.value as? String else { return nil }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func requireApproval(_ action: String, detail: String, subject: String) async throws {
        guard let approval else {
            throw ToolError.approvalDenied("git_workflow \(action) 需要用户审批,但未配置审批处理器。")
        }
        let request = ApprovalRequest(
            kind: .toolExecution,
            detail: "git_workflow\n\(detail)",
            subject: subject
        )
        let decision = await approval(request)
        guard decision != .reject else {
            throw ToolError.approvalDenied("用户拒绝 git_workflow: \(action)")
        }
    }
}
