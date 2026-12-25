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

private func makeTeamRepo() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-team-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    _ = try runGit(root, ["init", "-q", "-b", "main"])
    _ = try runGit(root, ["config", "user.email", "team-test@example.invalid"])
    _ = try runGit(root, ["config", "user.name", "Team Test"])
    try "base\n".write(to: root.appendingPathComponent("shared.txt"), atomically: true, encoding: .utf8)
    try "readme\n".write(to: root.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
    _ = try runGit(root, ["add", "."])
    _ = try runGit(root, ["commit", "-q", "-m", "base"])
    return root
}

private func teamResult(
    reply: String = "done",
    model: String = "gpt-4o-mini",
    promptTokens: Int = 0
) -> AgentResult {
    AgentResult(
        success: true, persona: "assistant", reply: reply, memories: [], engine: "tool-loop",
        trace: [], activeModel: model,
        usage: LLMUsage(promptTokens: promptTokens, completionTokens: 0, totalTokens: promptTokens)
    )
}

private final class TeamTestTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var _active = 0
    private var _maxActive = 0
    private var _order: [String] = []

    func begin(_ agentID: String) {
        lock.lock()
        _active += 1
        _maxActive = max(_maxActive, _active)
        _order.append(agentID)
        lock.unlock()
    }

    func end() {
        lock.lock(); _active -= 1; lock.unlock()
    }

    var maxActive: Int { lock.lock(); defer { lock.unlock() }; return _maxActive }
    var order: [String] { lock.lock(); defer { lock.unlock() }; return _order }
}

@Suite("N12 worktree 并行 Agent 团队", .serialized)
struct TeamTests {
    @Test("prepare + 并行执行: 独立 worktree/分支, 并发上限 2, 自动提交, 状态持久化")
    func parallelRun() async throws {
        let repo = try makeTeamRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let data = repo.deletingLastPathComponent().appendingPathComponent("team-data-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: data) }
        let coordinator = TeamCoordinator(dataDirectory: data)
        let inputs = [
            TeamTaskInput(title: "A", prompt: "do A"),
            TeamTaskInput(title: "B", prompt: "do B"),
            TeamTaskInput(title: "C", prompt: "do C"),
            TeamTaskInput(title: "D", prompt: "do D"),
        ]
        let prepared = try await coordinator.prepare(workspace: repo, tasks: inputs, maxConcurrency: 2)
        #expect(prepared.tasks.count == 4)
        #expect(prepared.maxConcurrency == 2)
        #expect(prepared.status == .prepared)
        #expect(Set(prepared.tasks.map(\.branch)).count == 4)
        for task in prepared.tasks {
            #expect(FileManager.default.fileExists(atPath: task.worktreePath))
            #expect(task.branch.hasPrefix("hive/"))
            #expect(task.branch.contains(task.agentID))
        }
        let tracker = TeamTestTracker()
        let executor: TeamExecutor = { task in
            tracker.begin(task.agentID)
            try? "work by \(task.agentID)\n".write(
                to: URL(fileURLWithPath: task.worktreePath).appendingPathComponent("\(task.agentID).txt"),
                atomically: true, encoding: .utf8
            )
            try? await Task.sleep(nanoseconds: 70_000_000)
            tracker.end()
            return teamResult(reply: "completed \(task.title)")
        }
        let session = await coordinator.run(teamID: prepared.id, executor: executor)
        #expect(session.status == .completed)
        #expect(session.completedCount == 4)
        #expect(session.failedCount == 0)
        #expect(tracker.maxActive == 2, "concurrency must be capped at 2")
        #expect(tracker.order.count == 4)
        for task in session.tasks {
            #expect(task.status == .completed)
            #expect(task.commitHash != nil)
            #expect(task.costUSD != nil)
            let status = try? GitWorkflowService(root: URL(fileURLWithPath: task.worktreePath)).status()
            #expect(status?.changedFiles.isEmpty == true, "agent worktree must be auto-committed clean")
            let file = URL(fileURLWithPath: task.worktreePath).appendingPathComponent("\(task.agentID).txt")
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
        let reloaded = try #require(await coordinator.session(teamID: prepared.id))
        #expect(reloaded.completedCount == 4)
        #expect(await coordinator.list().map(\.id) == [prepared.id])

        let merge = TeamMergeService(workspace: repo)
        let reviews = merge.review(team: reloaded)
        #expect(reviews.count == 4)
        for review in reviews {
            #expect(review.hasConflicts == false)
            #expect(review.aheadCommits >= 1)
            #expect(review.changedFiles.contains { $0.hasSuffix(".txt") && $0 != "shared.txt" })
            #expect(review.baseBranch == "main")
        }
    }

    @Test("暂停/恢复: pause 后不再启动新任务; resume 继续完成剩余; cancel 取消排队")
    func pauseResumeAndCancel() async throws {
        let repo = try makeTeamRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let data = repo.deletingLastPathComponent().appendingPathComponent("team-pause-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: data) }
        let coordinator = TeamCoordinator(dataDirectory: data)
        let prepared = try await coordinator.prepare(
            workspace: repo,
            tasks: [
                TeamTaskInput(title: "T1", prompt: "1"),
                TeamTaskInput(title: "T2", prompt: "2"),
                TeamTaskInput(title: "T3", prompt: "3"),
            ],
            maxConcurrency: 2
        )
        let tracker = TeamTestTracker()
        let executor: TeamExecutor = { task in
            tracker.begin(task.agentID)
            try? await Task.sleep(nanoseconds: 150_000_000)
            tracker.end()
            return teamResult()
        }
        let runTask = Task { await coordinator.run(teamID: prepared.id, executor: executor) }
        // 等待至少一个任务运行后暂停(此时并发 2 个应已启动,第 3 个 queued)
        for _ in 0..<100 {
            if let snap = await coordinator.session(teamID: prepared.id), snap.runningCount >= 1 { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        await coordinator.pause(teamID: prepared.id)
        // 等 running 都结束;暂停期间 queued 不应启动
        for _ in 0..<200 {
            if let snap = await coordinator.session(teamID: prepared.id), snap.runningCount == 0 { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        try? await Task.sleep(nanoseconds: 120_000_000)
        let paused = try #require(await coordinator.session(teamID: prepared.id))
        #expect(paused.status == .paused)
        #expect(paused.runningCount == 0)
        #expect(paused.queuedCount == 1)
        #expect(paused.completedCount == 2)
        #expect(tracker.order.count == 2, "queued task must not start while paused")

        await coordinator.resume(teamID: prepared.id)
        let finished = await runTask.value
        #expect(finished.status == .completed)
        #expect(finished.completedCount == 3)
        #expect(finished.queuedCount == 0)
        #expect(tracker.order.count == 3)

        // cancel: 排队任务变 cancelled,不启动
        let prepared2 = try await coordinator.prepare(
            workspace: repo,
            tasks: [
                TeamTaskInput(title: "C1", prompt: "1"),
                TeamTaskInput(title: "C2", prompt: "2"),
                TeamTaskInput(title: "C3", prompt: "3"),
            ],
            maxConcurrency: 2
        )
        let tracker2 = TeamTestTracker()
        let slow: TeamExecutor = { task in
            tracker2.begin(task.agentID)
            try? await Task.sleep(nanoseconds: 180_000_000)
            tracker2.end()
            return teamResult()
        }
        let run2 = Task { await coordinator.run(teamID: prepared2.id, executor: slow) }
        for _ in 0..<100 {
            if let snap = await coordinator.session(teamID: prepared2.id), snap.runningCount >= 1 { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        await coordinator.cancel(teamID: prepared2.id)
        let cancelled = await run2.value
        #expect(cancelled.status == .cancelled)
        #expect(cancelled.tasks.filter { $0.status == .cancelled }.count == 1)
        #expect(tracker2.order.count == 2, "third task must not start after cancel")
    }

    @Test("团队预算软上限: 已花费达预算后剩余 queued → skippedBudget,不自动中断已运行任务")
    func budgetSkipsQueued() async throws {
        let repo = try makeTeamRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let data = repo.deletingLastPathComponent().appendingPathComponent("team-budget-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: data) }
        var config = CostSettings()
        config.prices = ["gpt-4o-mini": ModelPrice(inputPerMillion: 1.0, outputPerMillion: 0)]
        let coordinator = TeamCoordinator(dataDirectory: data, costConfiguration: config)
        let prepared = try await coordinator.prepare(
            workspace: repo,
            tasks: (1...4).map { TeamTaskInput(title: "B\($0)", prompt: "task \($0)") },
            maxConcurrency: 2,
            budgetUSD: 0.5
        )
        let executor: TeamExecutor = { task in
            try? "budget \(task.agentID)\n".write(
                to: URL(fileURLWithPath: task.worktreePath).appendingPathComponent("\(task.agentID).txt"),
                atomically: true, encoding: .utf8
            )
            return teamResult(promptTokens: 1_000_000) // $1.0 each at override price
        }
        let session = await coordinator.run(teamID: prepared.id, executor: executor)
        #expect(session.budgetExhausted)
        #expect(session.status == .budgetExhausted)
        #expect(session.completedCount == 2)
        #expect(session.skippedCount == 2)
        #expect(abs(session.spentUSD - 2.0) < 0.000_001)
        #expect(session.tasks.filter { $0.status == .skippedBudget }.allSatisfy { $0.startedAt == nil })
    }

    @Test("合并审查/冲突: 先审后合并; master 变更后第二分支冲突→abort 清理; preferBranch 显式覆盖")
    func mergeReviewAndConflict() async throws {
        let repo = try makeTeamRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let data = repo.deletingLastPathComponent().appendingPathComponent("team-merge-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: data) }
        let coordinator = TeamCoordinator(dataDirectory: data)
        let prepared = try await coordinator.prepare(
            workspace: repo,
            tasks: [
                TeamTaskInput(title: "Agent 1", prompt: "edit shared as 1"),
                TeamTaskInput(title: "Agent 2", prompt: "edit shared as 2"),
            ],
            maxConcurrency: 2
        )
        let executor: TeamExecutor = { task in
            let dir = URL(fileURLWithPath: task.worktreePath)
            let value = task.agentID == "agent-1" ? "from-agent-1\n" : "from-agent-2\n"
            try? value.write(to: dir.appendingPathComponent("shared.txt"), atomically: true, encoding: .utf8)
            if task.agentID == "agent-1" {
                try? "only agent 1\n".write(to: dir.appendingPathComponent("a1.txt"), atomically: true, encoding: .utf8)
            }
            return teamResult()
        }
        let session = await coordinator.run(teamID: prepared.id, executor: executor)
        #expect(session.completedCount == 2)
        let merge = TeamMergeService(workspace: repo)
        let reviews = merge.review(team: session)
        #expect(reviews.count == 2)
        #expect(reviews.allSatisfy { $0.changedFiles.contains("shared.txt") })
        #expect(reviews.allSatisfy { !$0.hasConflicts })
        let task1 = session.tasks[0]
        let task2 = session.tasks[1]

        let first = merge.merge(team: session, taskID: task1.id)
        #expect(first.status == "merged")
        #expect(try String(contentsOf: repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "from-agent-1\n")
        #expect(FileManager.default.fileExists(atPath: repo.appendingPathComponent("a1.txt").path))

        // 第二分支基于旧 base;此时与已合并的 task1 冲突 → 默认 abort,工作区保持干净
        let conflicted = merge.merge(team: session, taskID: task2.id)
        #expect(conflicted.status == "conflict")
        #expect(conflicted.conflictFiles.contains("shared.txt"))
        let clean = try GitWorkflowService(root: repo).status()
        #expect(clean.changedFiles.filter { !$0.hasPrefix(".hive") }.isEmpty)
        #expect(try String(contentsOf: repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "from-agent-1\n")

        // 显式偏好分支覆盖冲突
        let resolved = merge.merge(team: session, taskID: task2.id, strategy: .preferBranch)
        #expect(resolved.status == "merged")
        #expect(resolved.strategy == "preferBranch")
        #expect(try String(contentsOf: repo.appendingPathComponent("shared.txt"), encoding: .utf8) == "from-agent-2\n")
        let cleanAfter = try GitWorkflowService(root: repo).status()
        #expect(cleanAfter.changedFiles.filter { !$0.hasPrefix(".hive") }.isEmpty)
        // 未完成/未知任务合并拒绝
        let unknown = merge.merge(team: session, taskID: "missing")
        #expect(unknown.status == "failed")
    }
    @Test("TaskPlan 联动: 团队任务标题匹配计划条目, 状态映射/保留用户条目/running+runID")
    func taskPlanSync() throws {
        var plan = TaskPlan(items: [
            TaskItem(content: "A", status: .pending, priority: .high, round: 1, origin: .user),
            TaskItem(content: "B", status: .pending, priority: .medium, round: 2, origin: .agent),
            TaskItem(content: "手动任务", status: .inProgress, priority: .low, round: 1, origin: .user),
        ], running: false, runID: "", revision: 7)
        let session = TeamSession(
            id: "team-sync", workspace: "/tmp", baseBranch: "main", createdAt: Date(), updatedAt: Date(),
            maxConcurrency: 2, budgetUSD: nil, spentUSD: 0, status: .running, paused: false,
            budgetExhausted: false,
            tasks: [
                TeamTask(id: "t1", title: "A", prompt: "p", status: .completed, agentID: "agent-1", branch: "b1", worktreePath: "/tmp/w1"),
                TeamTask(id: "t2", title: "B", prompt: "p", status: .running, agentID: "agent-2", branch: "b2", worktreePath: "/tmp/w2"),
            ]
        )
        let changed = TeamTaskPlanSync.apply(session, to: &plan)
        #expect(changed)
        #expect(plan.items[0].status == .completed)
        #expect(plan.items[0].origin == .user, "user origin preserved")
        #expect(plan.items[1].status == .inProgress)
        #expect(plan.items[2].status == .inProgress, "unmatched item untouched")
        #expect(plan.items[2].origin == .user)
        #expect(plan.running == true)
        #expect(plan.runID == "team-sync")
        #expect(plan.lastEditedBy == .agent)
        #expect(plan.revision == 7, "pure mapping does not bump revision")
        // 幂等:再次 apply 无变化
        #expect(TeamTaskPlanSync.apply(session, to: &plan) == false)
        // 完成态:running false
        var finished = session
        finished.status = .completed
        finished.tasks[1].status = .completed
        #expect(TeamTaskPlanSync.apply(finished, to: &plan) == true)
        #expect(plan.running == false)
        #expect(plan.items[1].status == .completed)
    }
}
