import Foundation

public enum TeamTaskStatus: String, Codable, Sendable {
    case queued
    case running
    case completed
    case failed
    case cancelled
    case skippedBudget
}

public enum TeamStatus: String, Codable, Sendable {
    case prepared
    case running
    case paused
    case completed
    case failed
    case cancelled
    case budgetExhausted
}

public struct TeamTask: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var prompt: String
    public var status: TeamTaskStatus
    public var agentID: String
    public var branch: String
    public var worktreePath: String
    public var runID: String?
    public var commitHash: String?
    public var resultSummary: String?
    public var error: String?
    public var costUSD: Double?
    public var startedAt: Date?
    public var finishedAt: Date?

    public init(
        id: String, title: String, prompt: String, status: TeamTaskStatus = .queued,
        agentID: String, branch: String, worktreePath: String,
        runID: String? = nil, commitHash: String? = nil, resultSummary: String? = nil,
        error: String? = nil, costUSD: Double? = nil, startedAt: Date? = nil, finishedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.prompt = prompt
        self.status = status
        self.agentID = agentID
        self.branch = branch
        self.worktreePath = worktreePath
        self.runID = runID
        self.commitHash = commitHash
        self.resultSummary = resultSummary
        self.error = error
        self.costUSD = costUSD
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }
}

public struct TeamSession: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var workspace: String
    public var baseBranch: String
    public var createdAt: Date
    public var updatedAt: Date
    public var maxConcurrency: Int
    public var budgetUSD: Double?
    public var spentUSD: Double
    public var status: TeamStatus
    public var paused: Bool
    public var budgetExhausted: Bool
    public var tasks: [TeamTask]

    public var completedCount: Int { tasks.filter { $0.status == .completed }.count }
    public var failedCount: Int { tasks.filter { $0.status == .failed }.count }
    public var queuedCount: Int { tasks.filter { $0.status == .queued }.count }
    public var runningCount: Int { tasks.filter { $0.status == .running }.count }
    public var skippedCount: Int { tasks.filter { $0.status == .skippedBudget }.count }

    public var summary: String {
        "\(id) · \(status.rawValue) · \(completedCount)/\(tasks.count) completed · \(runningCount) running · \(queuedCount) queued · failed \(failedCount) · skipped \(skippedCount) · $\(String(format: "%.4f", spentUSD))\(budgetUSD.map { String(format: " / $%.2f", $0) } ?? "")"
    }
}

public struct TeamTaskInput: Sendable, Equatable {
    public var title: String
    public var prompt: String
    public init(title: String, prompt: String) {
        self.title = title
        self.prompt = prompt
    }
}

public enum TeamError: Error, LocalizedError, Equatable {
    case notRepository(String)
    case invalidArgument(String)
    case teamNotFound(String)
    case missingTasks

    public var errorDescription: String? {
        switch self {
        case .notRepository(let path): return "团队需要 Git 工作区: \(path)"
        case .invalidArgument(let reason): return "团队参数无效: \(reason)"
        case .teamNotFound(let id): return "找不到团队会话: \(id)"
        case .missingTasks: return "至少需要一个团队任务"
        }
    }
}

public typealias TeamExecutor = @Sendable (TeamTask) async throws -> AgentResult

private struct TeamTaskOutcome: Sendable {
    let taskID: String
    let result: AgentResult?
    let commitHash: String?
    let error: String?
    let costUSD: Double
}

/// N12: worktree 并行 Agent 团队协调器。
/// - 每个任务一个独立 git worktree + 分支;并发上限 2...4
/// - pause/resume 只暂停新任务启动;运行中的任务让其完成;cancel 尽快取消排队任务
/// - 预算为软上限:启动前检查已花费;达到后剩余 queued → skippedBudget(不自动中断正在跑的任务)
/// - 自动提交每个 worktree 的改动;不自动 merge(由 TeamMergeService 单独审查/合并)
public actor TeamCoordinator {
    public let dataDirectory: URL
    public let teamsDirectory: URL
    private let costConfiguration: CostSettings
    private var pausedTeams: Set<String> = []
    private var cancelledTeams: Set<String> = []

    public init(dataDirectory: URL? = nil, costConfiguration: CostSettings = CostSettings()) {
        let base = dataDirectory ?? HandoffCapsuleService.defaultDataDirectory
        self.dataDirectory = base
        self.teamsDirectory = base.appendingPathComponent("teams", isDirectory: true)
        self.costConfiguration = costConfiguration
    }

    public static func defaultDataDirectory() -> URL {
        HandoffCapsuleService.defaultDataDirectory
    }

    private func fileURL(teamID: String) -> URL {
        teamsDirectory.appendingPathComponent("\(teamID).json")
    }

    public func list() -> [TeamSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: teamsDirectory, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(TeamSession.self, from: data)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    public func session(teamID: String) -> TeamSession? {
        guard let data = try? Data(contentsOf: fileURL(teamID: teamID)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TeamSession.self, from: data)
    }

    private func save(_ session: TeamSession) {
        var copy = session
        copy.updatedAt = Date()
        try? FileManager.default.createDirectory(at: teamsDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(copy) {
            try? data.write(to: fileURL(teamID: copy.id), options: .atomic)
        }
    }

    // MARK: - Prepare

    /// 为每个任务创建独立 worktree/分支;创建失败时清理已创建的 worktree。
    public func prepare(
        workspace: URL,
        tasks: [TeamTaskInput],
        maxConcurrency: Int = 2,
        budgetUSD: Double? = nil,
        baseBranch: String? = nil,
        teamID: String? = nil
    ) throws -> TeamSession {
        guard !tasks.isEmpty else { throw TeamError.missingTasks }
        guard tasks.count <= 8 else { throw TeamError.invalidArgument("最多 8 个团队任务") }
        let concurrency = min(4, max(2, maxConcurrency))
        let ws = workspace.standardizedFileURL.resolvingSymlinksInPath()
        let service = GitWorkflowService(root: ws)
        guard try service.status().isRepository else { throw TeamError.notRepository(ws.path) }
        let base = try service.currentBranch() ?? service.defaultBaseBranch()
        let created = teamID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? teamID!
            : "team-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6).lowercased())"
        guard created.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            throw TeamError.invalidArgument("team id 仅允许字母/数字/._-")
        }
        let short = String(created.suffix(10)).replacingOccurrences(of: ".", with: "-")
        var teamTasks: [TeamTask] = []
        var createdWorktrees: [String] = []
        do {
            for (index, input) in tasks.enumerated() {
                let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let prompt = input.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !prompt.isEmpty else { throw TeamError.invalidArgument("任务 \(index + 1) 的 prompt 为空") }
                let label = title.isEmpty ? "task-\(index + 1)" : title
                let agentID = "agent-\(index + 1)"
                let branch = "hive/\(short)/\(agentID)"
                let relative = ".hive/worktrees/\(short)/\(agentID)"
                _ = try service.addWorktree(name: branch, path: relative)
                let worktree = ws.appendingPathComponent(relative).path
                createdWorktrees.append(worktree)
                teamTasks.append(TeamTask(
                    id: "\(agentID)-\(UUID().uuidString.prefix(6).lowercased())",
                    title: label, prompt: prompt, status: .queued,
                    agentID: agentID, branch: branch, worktreePath: worktree
                ))
            }
            let session = TeamSession(
                id: created, workspace: ws.path, baseBranch: base,
                createdAt: Date(), updatedAt: Date(), maxConcurrency: concurrency,
                budgetUSD: budgetUSD, spentUSD: 0, status: .prepared, paused: false,
                budgetExhausted: false, tasks: teamTasks
            )
            save(session)
            return session
        } catch {
            // 回滚已创建的 worktree(仅删除本次团队创建的)。
            for path in createdWorktrees {
                _ = try? GitWorkflowService(root: ws).runGit(["worktree", "remove", "--force", path])
            }
            throw error
        }
    }

    // MARK: - Control

    public func pause(teamID: String) {
        pausedTeams.insert(teamID)
        if var session = session(teamID: teamID) {
            session.paused = true
            if session.status == .running { session.status = .paused }
            save(session)
        }
    }

    public func resume(teamID: String) {
        pausedTeams.remove(teamID)
        if var session = session(teamID: teamID) {
            session.paused = false
            if session.status == .paused { session.status = .running }
            save(session)
        }
    }

    public func cancel(teamID: String) {
        cancelledTeams.insert(teamID)
        pausedTeams.remove(teamID)
        if var session = session(teamID: teamID) {
            session.paused = false
            save(session)
        }
    }

    // MARK: - Run

    public func run(teamID: String, executor: @escaping TeamExecutor) async -> TeamSession {
        guard var session = session(teamID: teamID) else {
            return TeamSession(
                id: teamID, workspace: "", baseBranch: "", createdAt: Date(), updatedAt: Date(),
                maxConcurrency: 2, budgetUSD: nil, spentUSD: 0, status: .failed,
                paused: false, budgetExhausted: false, tasks: []
            )
        }
        session.status = .running
        session.paused = false
        pausedTeams.remove(teamID)
        cancelledTeams.remove(teamID)
        save(session)

        let ws = URL(fileURLWithPath: session.workspace)
        let maxC = session.maxConcurrency
        let budget = session.budgetUSD
        let costConfig = costConfiguration
        let autoCommit = true

        await withTaskGroup(of: TeamTaskOutcome.self) { group in
            var inFlight = 0
            var cancelledDrain = false
            while true {
                if cancelledTeams.contains(teamID) && !cancelledDrain {
                    cancelledDrain = true
                    group.cancelAll()
                }
                // 启动新任务(仅在未暂停/未取消/预算未耗尽时)
                while inFlight < maxC, !pausedTeams.contains(teamID), !cancelledTeams.contains(teamID) {
                    if let budget, session.spentUSD >= budget {
                        session.budgetExhausted = true
                        markQueued(&session, status: .skippedBudget, reason: "团队预算已耗尽")
                        break
                    }
                    guard let index = session.tasks.firstIndex(where: { $0.status == .queued }) else { break }
                    session.tasks[index].status = .running
                    session.tasks[index].startedAt = Date()
                    let task = session.tasks[index]
                    save(session)
                    inFlight += 1
                    group.addTask {
                        await Self.execute(
                            task: task, workspace: ws, costConfiguration: costConfig,
                            autoCommit: autoCommit, executor: executor
                        )
                    }
                }
                if inFlight == 0 {
                    if cancelledTeams.contains(teamID) {
                        markQueued(&session, status: .cancelled, reason: "团队已取消")
                        break
                    }
                    if session.tasks.contains(where: { $0.status == .queued }) {
                        if pausedTeams.contains(teamID) {
                            try? await Task.sleep(nanoseconds: 30_000_000)
                            continue
                        }
                        if session.budgetExhausted {
                            markQueued(&session, status: .skippedBudget, reason: "团队预算已耗尽")
                            break
                        }
                        continue
                    }
                    break
                }
                guard let outcome = await group.next() else { break }
                inFlight -= 1
                apply(outcome, to: &session)
                if pausedTeams.contains(teamID) {
                    session.paused = true
                    session.status = .paused
                }
                save(session)
            }
            group.cancelAll()
        }

        if cancelledTeams.contains(teamID) {
            session.status = .cancelled
            markQueued(&session, status: .cancelled, reason: "团队已取消")
        } else if session.budgetExhausted && session.tasks.contains(where: { $0.status == .skippedBudget }) {
            session.status = .budgetExhausted
        } else if pausedTeams.contains(teamID) {
            session.status = .paused
        } else if session.failedCount > 0 {
            session.status = .failed
        } else if session.tasks.allSatisfy({ $0.status == .completed || $0.status == .skippedBudget }) {
            session.status = .completed
        } else {
            session.status = .paused
        }
        session.paused = pausedTeams.contains(teamID)
        save(session)
        return session
    }

    private func markQueued(_ session: inout TeamSession, status: TeamTaskStatus, reason: String) {
        for index in session.tasks.indices where session.tasks[index].status == .queued {
            session.tasks[index].status = status
            session.tasks[index].finishedAt = Date()
            session.tasks[index].error = reason
        }
    }

    private func apply(_ outcome: TeamTaskOutcome, to session: inout TeamSession) {
        guard let index = session.tasks.firstIndex(where: { $0.id == outcome.taskID }) else { return }
        session.spentUSD += outcome.costUSD
        session.tasks[index].costUSD = outcome.costUSD
        session.tasks[index].finishedAt = Date()
        if let result = outcome.result {
            session.tasks[index].status = .completed
            session.tasks[index].resultSummary = String(result.reply.prefix(1_500))
            session.tasks[index].commitHash = outcome.commitHash
            session.tasks[index].error = nil
        } else {
            session.tasks[index].status = .failed
            session.tasks[index].error = outcome.error ?? "任务失败"
        }
    }

    /// 在工作树中执行一个任务,自动提交改动并估算成本(不触发 merge)。
    nonisolated private static func execute(
        task: TeamTask,
        workspace: URL,
        costConfiguration: CostSettings,
        autoCommit: Bool,
        executor: @escaping TeamExecutor
    ) async -> TeamTaskOutcome {
        do {
            let result = try await executor(task)
            var commitHash: String?
            if autoCommit {
                let git = GitWorkflowService(root: URL(fileURLWithPath: task.worktreePath))
                if let status = try? git.status(), !status.changedFiles.isEmpty {
                    _ = try? git.stage(paths: [])
                    if let commit = try? git.commit(message: "team: \(task.title)"), !commit.hash.isEmpty {
                        commitHash = commit.hash
                    }
                } else if let head = try? git.runGit(["rev-parse", "HEAD"])?.stdout.trimmingCharacters(in: .whitespacesAndNewlines), !head.isEmpty {
                    commitHash = head
                }
            }
            let cost = result.costUSD ?? CostGovernor(configuration: costConfiguration).costUSD(
                model: result.activeModel, usage: result.usage
            )
            return TeamTaskOutcome(taskID: task.id, result: result, commitHash: commitHash, error: nil, costUSD: cost)
        } catch {
            return TeamTaskOutcome(taskID: task.id, result: nil, commitHash: nil, error: error.localizedDescription, costUSD: 0)
        }
    }

    // MARK: - Production executor

    /// 生产执行器:每个 agent 在自己 worktree 中以 sandbox 模式运行 HeadlessRunner/AgentLoop;
    /// 无审批回调 → approval-gated 工具拒绝;不递归团队/子代理由 AgentLoop sandbox 约束。
    public nonisolated static func makeProductionExecutor(
        dataDirectory: URL? = nil,
        keychainService: String = "com.hiveharness.app",
        persona: String = "assistant",
        modelOverride: String? = nil
    ) -> TeamExecutor {
        let data = dataDirectory ?? defaultDataDirectory()
        let sharedConfig = data.appendingPathComponent("config.json")
        return { task in
            // 每个 agent 独立 SQLite DB/成本账本目录,避免并行 AgentLoop 并发写同一 agent.db;
            // 模型配置仍读取共享 config.json,Keychain service 相同。
            let agentData = data.appendingPathComponent("team-runs", isDirectory: true)
                .appendingPathComponent(task.id, isDirectory: true)
            let runner = HeadlessRunner(
                workspace: URL(fileURLWithPath: task.worktreePath, isDirectory: true),
                mode: .sandbox,
                dataDirectory: agentData,
                configURL: sharedConfig,
                approvalHandler: nil,
                keychain: KeychainStore(service: keychainService),
                modelOverride: modelOverride
            )
            let message = """
            [团队任务 \(task.agentID)] \(task.title)
            你正在独立 worktree/分支 \(task.branch) 中工作。只修改本 worktree;不要切换分支/合并/推送。
            完成后简要总结改动;团队协调器会自动提交本 worktree 的改动。

            \(task.prompt)
            """
            let outcome = try await runner.run(
                message: message,
                persona: persona,
                threadID: "team_\(task.agentID)_\(task.id.prefix(16))"
            )
            return outcome.result
        }
    }
}

/// N12b: 将团队任务状态同步到当前会话的预测任务面板(按任务标题匹配既有 TaskPlan 条目;
/// 不改动其它条目/用户内容;只更新匹配项状态与 running/runID)。
public enum TeamTaskPlanSync {
    public static func apply(_ session: TeamSession, to plan: inout TaskPlan) -> Bool {
        var changed = false
        for index in plan.items.indices {
            guard let task = session.tasks.first(where: { $0.title == plan.items[index].content }) else { continue }
            let status: TaskStatus
            switch task.status {
            case .queued, .failed, .skippedBudget: status = .pending
            case .running: status = .inProgress
            case .completed: status = .completed
            case .cancelled: status = .cancelled
            }
            if plan.items[index].status != status {
                plan.items[index].status = status
                changed = true
            }
        }
        let active = session.status == .running || session.status == .prepared || session.status == .paused
        if plan.running != active {
            plan.running = active
            changed = true
        }
        if active, plan.runID != session.id {
            plan.runID = session.id
            changed = true
        }
        if changed { plan.lastEditedBy = .agent }
        return changed
    }
}

// MARK: - Merge review / conflict handling

public enum TeamMergeStrategy: String, Codable, Sendable, CaseIterable {
    case abort
    case preferBranch
    case preferBase
}

public struct TeamMergeReview: Codable, Sendable, Equatable, Identifiable {
    public var taskID: String
    public var agentID: String
    public var title: String
    public var branch: String
    public var commitHash: String?
    public var changedFiles: [String]
    public var aheadCommits: Int
    public var hasConflicts: Bool
    public var conflictFiles: [String]
    public var baseBranch: String

    public var id: String { taskID }
}

public struct TeamMergeResult: Codable, Sendable, Equatable {
    public var taskID: String
    public var branch: String
    public var status: String
    public var strategy: String
    public var message: String
    public var conflictFiles: [String]
}

public struct TeamMergeService: Sendable {
    public let workspace: URL
    public let gitPath: String

    public init(workspace: URL, gitPath: String = "/usr/bin/git") {
        self.workspace = workspace.standardizedFileURL.resolvingSymlinksInPath()
        self.gitPath = gitPath
    }

    private func git(_ args: [String]) -> GitCommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = ["-C", workspace.path] + args
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            return GitCommandOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription, timedOut: false)
        }
        process.waitUntilExit()
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return GitCommandOutput(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr, timedOut: false)
    }

    private func changedFiles(base: String, branch: String) -> [String] {
        let diff = git(["diff", "--name-only", "\(base)...\(branch)"])
        guard diff.exitCode == 0 else { return [] }
        return diff.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    private func aheadCommits(base: String, branch: String) -> Int {
        let count = git(["rev-list", "--count", "\(base)..\(branch)"])
        return Int(count.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private func conflicts(base: String, branch: String) -> [String] {
        let result = git(["merge-tree", "--write-tree", "--name-only", base, branch])
        guard result.exitCode != 0 else { return [] }
        let lines = result.stdout.components(separatedBy: "\n")
        let first = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isTree = first.count == 40 && first.allSatisfy { $0.isHexDigit }
        let candidates = isTree ? Array(lines.dropFirst()) : lines
        return candidates.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { line in
            !line.isEmpty && !line.hasPrefix("Auto-merging") && !line.hasPrefix("CONFLICT")
                && !line.hasPrefix("Merge conflict") && !line.contains(" ")
        }
    }

    /// 只读审查(不修改工作区/分支):每个已完成任务的改动文件、ahead commits、冲突预检。
    public func review(team: TeamSession) -> [TeamMergeReview] {
        team.tasks.filter { $0.status == .completed }.map { task in
            let branchExists = git(["rev-parse", "--verify", "--quiet", "refs/heads/\(task.branch)"]).exitCode == 0
            let files = branchExists ? changedFiles(base: team.baseBranch, branch: task.branch) : []
            let ahead = branchExists ? aheadCommits(base: team.baseBranch, branch: task.branch) : 0
            let conflict = branchExists ? conflicts(base: team.baseBranch, branch: task.branch) : []
            let head = git(["rev-parse", task.branch]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return TeamMergeReview(
                taskID: task.id, agentID: task.agentID, title: task.title, branch: task.branch,
                commitHash: head.isEmpty ? task.commitHash : head, changedFiles: files,
                aheadCommits: ahead, hasConflicts: !conflict.isEmpty, conflictFiles: conflict,
                baseBranch: team.baseBranch
            )
        }
    }

    /// 显式合并到 base 分支(需 base 分支干净且当前检出);冲突默认 abort 并返回冲突文件。
    /// preferBranch/preferBase 用 `-X theirs/-X ours` 显式覆盖冲突(用户主动选择,非自动)。
    public func merge(team: TeamSession, taskID: String, strategy: TeamMergeStrategy = .abort) -> TeamMergeResult {
        guard let task = team.tasks.first(where: { $0.id == taskID }) else {
            return TeamMergeResult(taskID: taskID, branch: "", status: "failed", strategy: strategy.rawValue, message: "找不到任务", conflictFiles: [])
        }
        guard task.status == .completed else {
            return TeamMergeResult(taskID: taskID, branch: task.branch, status: "failed", strategy: strategy.rawValue, message: "任务未完成,不能合并", conflictFiles: [])
        }
        let base = team.baseBranch
        let branch = task.branch
        let onBase = git(["rev-parse", "--abbrev-ref", "HEAD"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines) == base
        // 忽略未跟踪文件:.hive/worktrees 等工作区元数据不应阻止合并;仅要求已跟踪改动干净。
        let clean = git(["status", "--porcelain", "--untracked-files=no"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard onBase, clean else {
            return TeamMergeResult(
                taskID: taskID, branch: branch, status: "failed", strategy: strategy.rawValue,
                message: "合并前要求工作区干净且已检出 base 分支 \(base)", conflictFiles: []
            )
        }
        guard aheadCommits(base: base, branch: branch) > 0 else {
            return TeamMergeResult(taskID: taskID, branch: branch, status: "noChanges", strategy: strategy.rawValue, message: "分支没有相对 base 的新提交", conflictFiles: [])
        }
        let preConflicts = conflicts(base: base, branch: branch)
        if !preConflicts.isEmpty && strategy == .abort {
            return TeamMergeResult(
                taskID: taskID, branch: branch, status: "conflict", strategy: strategy.rawValue,
                message: "合并前冲突预检失败;工作区未修改。可选择 preferBranch/preferBase 或在 worktree/分支中解决冲突后重试。",
                conflictFiles: preConflicts
            )
        }
        var mergeArgs = ["merge", "--no-ff", "-m", "Merge team task \(task.agentID): \(task.title)", branch]
        if strategy == .preferBranch { mergeArgs = ["merge", "--no-ff", "-X", "theirs", "-m", "Merge team task \(task.agentID): \(task.title)", branch] }
        if strategy == .preferBase { mergeArgs = ["merge", "--no-ff", "-X", "ours", "-m", "Merge team task \(task.agentID): \(task.title)", branch] }
        var result = git(mergeArgs)
        if result.exitCode != 0 {
            let conflictFiles = git(["diff", "--name-only", "--diff-filter=U"]).stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            _ = git(["merge", "--abort"])
            // 若 abort 因无 MERGE_HEAD 失败,尽力恢复干净。
            if !git(["status", "--porcelain"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               git(["rev-parse", "--verify", "--quiet", "MERGE_HEAD"]).exitCode == 0 {
                _ = git(["merge", "--abort"])
            }
            if strategy == .abort {
                return TeamMergeResult(
                    taskID: taskID, branch: branch, status: "conflict", strategy: strategy.rawValue,
                    message: "合并冲突,已 abort 并恢复工作区: \(result.stderr.prefix(500))",
                    conflictFiles: conflictFiles.isEmpty ? preConflicts : conflictFiles
                )
            }
            return TeamMergeResult(
                taskID: taskID, branch: branch, status: "failed", strategy: strategy.rawValue,
                message: "合并失败: \(result.stderr.prefix(500))", conflictFiles: conflictFiles
            )
        }
        return TeamMergeResult(taskID: taskID, branch: branch, status: "merged", strategy: strategy.rawValue, message: "已合并 \(task.agentID) → \(base)", conflictFiles: [])
    }
}

private extension GitWorkflowService {
    func runGit(_ args: [String]) throws -> GitCommandOutput? {
        // 复用 GitWorkflowService 内部 git 不可见;用 Process 执行(仅用于 worktree 清理/HEAD)。
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", root.path] + args
        let out = Pipe(); let err = Pipe()
        process.standardOutput = out; process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return GitCommandOutput(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr, timedOut: false)
    }
}
