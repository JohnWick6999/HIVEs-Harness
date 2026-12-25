import Darwin
import Foundation

public struct GitCommandOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public var succeeded: Bool { exitCode == 0 && !timedOut }
    public var summary: String {
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return [out, err].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

public struct GitStatusInfo: Sendable, Equatable {
    public let isRepository: Bool
    public let branch: String?
    public let statusShort: String
    public let changedFiles: [String]
}

public struct GitCommitInfo: Sendable, Equatable {
    public let hash: String
    public let shortHash: String
    public let message: String
    public let branch: String?
}

public struct GitPushResult: Sendable, Equatable {
    public let branch: String
    public let remote: String
    public let output: String
}

public struct PullRequestDraft: Codable, Sendable, Equatable {
    public var title: String
    public var body: String
    public var base: String
    public var head: String
    public var remote: String

    public init(title: String, body: String = "", base: String, head: String, remote: String = "origin") {
        self.title = title
        self.body = body
        self.base = base
        self.head = head
        self.remote = remote
    }
}

public struct PullRequestResult: Sendable, Equatable {
    public let url: String?
    public let output: String
}

public enum GitWorkflowError: Error, LocalizedError, Equatable {
    case notRepository
    case invalidArgument(String)
    case gitFailed(String)
    case ghUnavailable(String)
    case commandFailed(exitCode: Int32, output: String)

    public var errorDescription: String? {
        switch self {
        case .notRepository:
            return "当前工作区不是 Git 仓库;请先初始化 Git 或切到 Git 仓库。"
        case .invalidArgument(let detail):
            return detail
        case .gitFailed(let detail):
            return "Git 操作失败: \(detail)"
        case .ghUnavailable(let path):
            return "找不到可用的 GitHub CLI(gh): \(path)。请安装 gh 并登录(gh auth login),或先仅做本地 branch/commit。"
        case .commandFailed(let code, let output):
            return "命令失败(exit \(code)): \(output.prefix(2_000))"
        }
    }
}

/// N4: 工作区 Git 工作流服务。只操作当前工作区;push/PR 由工具层强制审批。
/// 不提供 force push,不自动推送;PR 创建调用本机 `gh`(需已登录)。
public struct GitWorkflowService: Sendable {
    public let root: URL
    public let gitPath: String
    public let ghPath: String
    private let environment: [String: String]

    public init(
        root: URL,
        gitPath: String = "/usr/bin/git",
        ghPath: String? = nil,
        environment: [String: String]? = nil
    ) {
        self.root = root
        self.gitPath = gitPath
        self.ghPath = ghPath ?? Self.locateGH()
        self.environment = environment ?? ProcessInfo.processInfo.environment
    }

    public static func locateGH() -> String {
        for candidate in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"] {
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return "/opt/homebrew/bin/gh"
    }

    // MARK: - read only

    public func status() throws -> GitStatusInfo {
        let inside = try git(["rev-parse", "--is-inside-work-tree"])
        guard inside.succeeded, inside.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true" else {
            return GitStatusInfo(isRepository: false, branch: nil, statusShort: "", changedFiles: [])
        }
        let branch = try currentBranch()
        let status = try git(["status", "--short"])
        let short = status.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = short.split(separator: "\n").compactMap { line -> String? in
            let value = String(line)
            guard value.count > 3 else { return nil }
            let path = String(value.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            let last = path.components(separatedBy: " -> ").last ?? path
            return last
        }
        return GitStatusInfo(isRepository: true, branch: branch, statusShort: short, changedFiles: files)
    }

    public func currentBranch() throws -> String? {
        let result = try git(["rev-parse", "--abbrev-ref", "HEAD"])
        guard result.succeeded else { return nil }
        let branch = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return branch.isEmpty || branch == "HEAD" ? nil : branch
    }

    public func branches() throws -> [String] {
        let result = try git(["branch", "--format=%(refname:short)"])
        guard result.succeeded else { return [] }
        return result.stdout.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.sorted()
    }

    public func defaultBaseBranch() throws -> String {
        let symbolic = try git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"])
        if symbolic.succeeded {
            let value = symbolic.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("origin/") { return String(value.dropFirst("origin/".count)) }
            if !value.isEmpty { return value }
        }
        let local = try branches()
        if local.contains("main") { return "main" }
        if local.contains("master") { return "master" }
        return try currentBranch() ?? "main"
    }

    public func diff() throws -> String {
        let unstaged = try git(["diff"])
        var parts: [String] = []
        if !unstaged.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(unstaged.stdout)
        }
        let staged = try git(["diff", "--cached"])
        if !staged.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("--- staged ---\n" + staged.stdout)
        }
        if parts.isEmpty {
            let status = try status()
            return status.isRepository ? "（工作区没有未提交的文本 diff;未跟踪文件见 git status）" : "（不是 Git 仓库）"
        }
        return String(parts.joined(separator: "\n\n").prefix(64_000))
    }

    /// 只读代码评审摘要:分支/状态/文件清单/stat/diff 摘要。
    public func reviewSummary() throws -> String {
        let info = try status()
        guard info.isRepository else { throw GitWorkflowError.notRepository }
        let stat = try git(["diff", "--stat"])
        let stagedStat = try git(["diff", "--cached", "--stat"])
        var lines: [String] = []
        lines.append("分支: \(info.branch ?? "(detached HEAD)")")
        lines.append("工作区变更:")
        lines.append(info.statusShort.isEmpty ? "  (无)" : info.statusShort.split(separator: "\n").map { "  \($0)" }.joined(separator: "\n"))
        if !stat.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("未暂存 diff stat:\n\(stat.stdout.trimmingCharacters(in: .newlines))")
        }
        if !stagedStat.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("已暂存 diff stat:\n\(stagedStat.stdout.trimmingCharacters(in: .newlines))")
        }
        lines.append("提交前建议: 确认变更范围/测试结果/敏感信息;运行测试后再 commit/push。")
        return lines.joined(separator: "\n")
    }

    // MARK: - local mutations

    public func createOrSwitchBranch(_ rawName: String) throws -> String {
        let name = try validatedBranchName(rawName)
        let exists = try git(["show-ref", "--verify", "--quiet", "refs/heads/\(name)"])
        if exists.succeeded {
            let result = try git(["switch", name])
            guard result.succeeded else { throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary) }
            return "已切换分支: \(name)"
        }
        let result = try git(["switch", "-c", name])
        guard result.succeeded else { throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary) }
        return "已创建并切换分支: \(name)"
    }

    public func stage(paths: [String] = []) throws -> String {
        guard try status().isRepository else { throw GitWorkflowError.notRepository }
        let cleaned = try paths.map { try validatedRelativePath($0) }
        let args = ["add", "-A"] + (cleaned.isEmpty ? [] : ["--"] + cleaned)
        let result = try git(args)
        guard result.succeeded else { throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary) }
        return cleaned.isEmpty ? "已暂存全部变更" : "已暂存: \(cleaned.joined(separator: ", "))"
    }

    public func commit(message rawMessage: String) throws -> GitCommitInfo {
        guard try status().isRepository else { throw GitWorkflowError.notRepository }
        let message = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { throw GitWorkflowError.invalidArgument("commit message 不能为空") }
        guard message.count <= 4_000 else { throw GitWorkflowError.invalidArgument("commit message 过长(最多 4000 字符)") }
        let result = try git(["commit", "-m", message])
        guard result.succeeded else { throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary) }
        let hashResult = try git(["rev-parse", "HEAD"])
        let hash = hashResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortResult = try git(["rev-parse", "--short", "HEAD"])
        let short = shortResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return GitCommitInfo(hash: hash, shortHash: short, message: message, branch: try currentBranch())
    }

    public func addWorktree(name rawName: String, path rawPath: String? = nil) throws -> String {
        let branch = try validatedBranchName(rawName)
        let relative = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ".hive/worktrees/\(branch.replacingOccurrences(of: "/", with: "-"))"
        let clean = try validatedRelativePath(relative)
        let target = URL(fileURLWithPath: Self.realPath(root.path) + "/" + clean)
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw GitWorkflowError.invalidArgument("worktree 路径已存在: \(clean)")
        }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let exists = try git(["show-ref", "--verify", "--quiet", "refs/heads/\(branch)"])
        let args = exists.succeeded ? ["worktree", "add", target.path, branch] : ["worktree", "add", "-b", branch, target.path]
        let result = try git(args)
        guard result.succeeded else {
            try? FileManager.default.removeItem(at: target)
            throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary)
        }
        return "已创建 worktree: \(target.path) (分支 \(branch))"
    }

    // MARK: - remote mutations

    public func push(remote rawRemote: String? = nil, branch rawBranch: String? = nil) throws -> GitPushResult {
        guard try status().isRepository else { throw GitWorkflowError.notRepository }
        let remote = try validatedRemote(rawRemote ?? "origin")
        let branch = try validatedBranchName(rawBranch ?? (try currentBranch() ?? ""))
        let check = try git(["remote", "get-url", remote])
        guard check.succeeded else {
            throw GitWorkflowError.invalidArgument("未找到 git remote「\(remote)」;请先配置远端。")
        }
        let result = try git(["push", "-u", remote, branch], timeout: 120)
        guard result.succeeded else {
            throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary)
        }
        return GitPushResult(branch: branch, remote: remote, output: result.summary)
    }

    public func createPullRequest(_ draft: PullRequestDraft) throws -> PullRequestResult {
        guard try status().isRepository else { throw GitWorkflowError.notRepository }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 500 else {
            throw GitWorkflowError.invalidArgument("PR title 不能为空且不超过 500 字符")
        }
        guard draft.body.count <= 30_000 else { throw GitWorkflowError.invalidArgument("PR body 过长(最多 30000 字符)") }
        let base = try validatedBranchName(draft.base)
        let head = try validatedBranchName(draft.head)
        guard base != head else { throw GitWorkflowError.invalidArgument("PR base 与 head 不能相同") }
        guard FileManager.default.isExecutableFile(atPath: ghPath) else {
            throw GitWorkflowError.ghUnavailable(ghPath)
        }
        let args = ["pr", "create", "--base", base, "--head", head, "--title", title, "--body", draft.body]
        let result = try run(executable: ghPath, arguments: args, timeout: 120)
        guard result.succeeded else {
            throw GitWorkflowError.commandFailed(exitCode: result.exitCode, output: result.summary)
        }
        let url = result.stdout.split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .last { $0.hasPrefix("https://") }
        return PullRequestResult(url: url, output: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - validation

    private func validatedBranchName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200, !name.hasPrefix("-") else {
            throw GitWorkflowError.invalidArgument("分支名无效: \(raw)")
        }
        let result = try git(["check-ref-format", "--branch", name])
        guard result.succeeded else { throw GitWorkflowError.invalidArgument("分支名无效: \(raw)") }
        return name
    }

    private func validatedRemote(_ raw: String) throws -> String {
        let remote = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remote.isEmpty, remote.count <= 100, remote.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            throw GitWorkflowError.invalidArgument("remote 名称无效: \(raw)")
        }
        return remote
    }

    private func validatedRelativePath(_ raw: String) throws -> String {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, !path.hasPrefix("/") else { throw GitWorkflowError.invalidArgument("路径必须为工作区内相对路径: \(raw)") }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0 == ".." || $0.isEmpty || $0 == "." }) else {
            throw GitWorkflowError.invalidArgument("路径不允许包含 .. 或空段: \(raw)")
        }
        return path
    }

    // MARK: - process

    private func git(_ arguments: [String], timeout: TimeInterval = 60) throws -> GitCommandOutput {
        try run(executable: gitPath, arguments: ["-C", root.path] + arguments, timeout: timeout)
    }

    private func run(executable: String, arguments: [String], timeout: TimeInterval) throws -> GitCommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = root
        var env = self.environment
        let extraPath = "/opt/homebrew/bin:/usr/local/bin"
        if let current = env["PATH"], !current.isEmpty {
            env["PATH"] = current + ":" + extraPath
        } else {
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:" + extraPath
        }
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_PAGER"] = "cat"
        env["GH_PROMPT_DISABLED"] = "1"
        process.environment = env

        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-git-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let outURL = base.appendingPathComponent("stdout")
        let errURL = base.appendingPathComponent("stderr")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: outURL)
        let errHandle = try FileHandle(forWritingTo: errURL)
        process.standardOutput = outHandle
        process.standardError = errHandle
        process.standardInput = FileHandle.nullDevice

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }
        do {
            try process.run()
        } catch {
            try? outHandle.close()
            try? errHandle.close()
            throw GitWorkflowError.commandFailed(exitCode: -1, output: error.localizedDescription)
        }
        let wait = semaphore.wait(timeout: .now() + timeout)
        var timedOut = false
        if wait == .timedOut {
            timedOut = true
            process.terminate()
            _ = semaphore.wait(timeout: .now() + 2)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        try? outHandle.close()
        try? errHandle.close()
        let stdout = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        let code: Int32 = timedOut ? -1 : process.terminationStatus
        return GitCommandOutput(
            exitCode: code,
            stdout: String(stdout.prefix(100_000)),
            stderr: String(stderr.prefix(100_000)),
            timedOut: timedOut
        )
    }

    static func realPath(_ path: String) -> String {
        path.withCString { pointer in
            guard let resolved = Darwin.realpath(pointer, nil) else {
                return URL(fileURLWithPath: path).standardizedFileURL.path
            }
            defer { free(resolved) }
            return String(cString: resolved)
        }
    }
}
