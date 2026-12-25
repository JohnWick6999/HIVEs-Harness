import SwiftUI
import HiveHarnessCore

/// N12b: App 团队面板 — 用当前预测任务面板创建 worktree 团队,查看/暂停/恢复/取消/审查/合并。
struct TeamView: View {
    @Environment(AppState.self) private var state
    @State private var goal: String = ""
    @State private var concurrency: Int = 2
    @State private var budgetText: String = ""
    // N12b/Beta: 审查在 detached task 中运行并缓存;严禁在 SwiftUI body 里同步执行 git 子进程。
    @State private var reviewsByTeam: [String: [TeamMergeReview]] = [:]
    @State private var reviewingTeams: Set<String> = []
    @State private var reviewNotice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.t("worktree 并行团队", "Worktree team")).font(.headline)
                            HelpHintButton(anchor: "team")
                        }
                            .font(.title2.weight(.bold))
                        Text(L10n.t("用当前预测任务面板创建团队:每个任务一个独立 worktree/分支 + sandbox Agent;并发 2–4;可暂停/恢复/取消、审查与合并。", "Create a team from the current forecast task panel: each task gets its own worktree/branch + sandbox Agent; concurrency 2–4; pause/resume/cancel, review, and merge."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await state.refreshTeams() } } label: { Label(L10n.t("刷新", "Refresh"), systemImage: "arrow.clockwise") }
                }

                if let message = state.teamMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let notice = reviewNotice {
                    Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }

                createSection
                if !state.teamSessions.isEmpty {
                    ForEach(state.teamSessions) { session in
                        teamRow(session)
                    }
                } else {
                    Text(L10n.t("还没有团队会话。用上面的任务计划创建,或 CLI: hive team run --workspace <git-repo> --task …", "No team sessions yet. Create one from the task plan above, or via CLI: hive team run --workspace <git-repo> --task …"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hiveCard(padding: 0, corner: 10)
                }

                Text(L10n.t("""
                说明:
                • 团队任务来自当前会话「预测任务面板」中未完成项(最多 4 个);任务标题与计划条目一致,执行中会回写计划状态(排队→待办/运行→进行中/完成→已完成);用户自己添加的其它条目不被改动。
                • 每个 agent 在自己的 worktree 中自动提交改动;不自动合并/推送。合并前用「审查」查看改动文件/冲突;默认冲突则 abort,可显式选择「分支优先/base 优先」覆盖。
                • 当前工作区必须是 Git 仓库;团队任务/工位持久化在 teams/。
                • 暂停只阻止新任务启动(运行中的任务会完成);恢复后继续排队任务;取消会取消排队任务。
                """, "\n                Notes:\n                • Team tasks come from unfinished items in this session's forecast task panel (up to 4); task titles match plan entries, and status is written back while running (queued → to do / running → in progress / completed → completed). Other entries you added are left untouched.\n                • Each agent commits its changes automatically in its own worktree; nothing is merged or pushed automatically. Use \"Review\" before merging to inspect changed files/conflicts; by default a conflict aborts, or explicitly choose \"Branch wins / Base wins\" to override.\n                • The current workspace must be a Git repository; team tasks and worktrees are persisted under teams/.\n                • Pausing only stops new tasks from starting (running tasks finish); resuming continues queued tasks; cancelling cancels queued tasks.\n                "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(4)
        }
        .onAppear {
            if goal.isEmpty { goal = state.teamDefaultGoal }
        }
        .task {
            await state.refreshTeams()
            await state.refreshTeamWorkspaceGitState()
            await autoReviewCompletedTeams()
        }
        .onChange(of: state.teamSessions) { _, _ in
            Task { await autoReviewCompletedTeams() }
        }
    }

    private func autoReviewCompletedTeams() async {
        for session in state.teamSessions where session.tasks.contains(where: { $0.status == .completed }) {
            if reviewsByTeam[session.id] == nil, !reviewingTeams.contains(session.id) {
                await loadReviews(for: session)
            }
        }
    }

    /// 在后台线程运行 git merge-tree/diff 审查;完成后回主线程更新缓存,避免阻塞/重入 SwiftUI 渲染。
    private func loadReviews(for session: TeamSession) async {
        guard !reviewingTeams.contains(session.id) else { return }
        reviewingTeams.insert(session.id)
        reviewNotice = nil
        let workspace = URL(fileURLWithPath: session.workspace)
        let reviews = await Task.detached(priority: .userInitiated) {
            TeamMergeService(workspace: workspace).review(team: session)
        }.value
        reviewsByTeam[session.id] = reviews
        reviewingTeams.remove(session.id)
        if reviews.isEmpty {
            reviewNotice = L10n.t("没有可审查的已完成任务(需任务状态为 completed 且有提交/分支)。", "No completed tasks to review (a task must have status completed and a commit/branch).")
        }
    }

    private var createSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("用当前任务计划创建团队", "Create a team from the current task plan")).font(.headline)
                Spacer()
                Text(L10n.t("\(state.teamPlanCandidates.count) 个未完成任务", "\(state.teamPlanCandidates.count) unfinished tasks") + (state.teamPlanCandidates.count > 4 ? L10n.t("(取前 4 个)", "(first 4)") : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !state.isTeamWorkspaceGitRepo {
                Text(L10n.t("当前工作区不是 Git 仓库:worktree 团队不可用。请先在当前工作区 git init(或切换 Git 工作区)。", "The current workspace is not a Git repository: worktree teams are unavailable. Run git init here first (or switch to a Git workspace)."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if state.teamPlanCandidates.isEmpty {
                Text(L10n.t("预测任务面板没有未完成任务。先在聊天里创建任务计划(或让 Agent 用 todowrite 建任务),再回来创建团队。", "The forecast task panel has no unfinished tasks. Create a task plan in chat first (or have the Agent create tasks with todowrite), then come back to create a team."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(state.teamPlanCandidates.prefix(4)) { item in
                        Text("• \(item.content)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            TextField(L10n.t("团队目标(可选;默认最近一条用户消息)", "Team goal (optional; defaults to the latest user message)"), text: $goal)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                Picker(L10n.t("并发", "Concurrency"), selection: $concurrency) {
                    Text("2 agents").tag(2)
                    Text("3 agents").tag(3)
                    Text("4 agents").tag(4)
                }
                .pickerStyle(.segmented)
                .frame(width: 230)
                TextField(L10n.t("软预算 USD(可选)", "Soft budget USD (optional)"), text: $budgetText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Button {
                    let budget = Double(budgetText.trimmingCharacters(in: .whitespacesAndNewlines))
                    Task {
                        await state.startTeamFromPlan(goal: goal, maxConcurrency: concurrency, budgetUSD: budget)
                    }
                } label: {
                    Label(L10n.t("创建团队并运行", "Create team and run"), systemImage: "person.3.fill")
                }
                .disabled(!state.isTeamWorkspaceGitRepo || state.teamPlanCandidates.isEmpty || state.isBusy || !state.teamRunningIDs.isEmpty)
                Spacer()
            }
            .font(.caption)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiveCard(padding: 0, corner: 10)
    }

    private func teamRow(_ session: TeamSession) -> some View {
        let reviews = reviewsByTeam[session.id] ?? []
        let active = state.teamRunningIDs.contains(session.id)
        let isReviewing = reviewingTeams.contains(session.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(session.id).font(.callout.weight(.semibold)).lineLimit(1)
                badge(session.status.rawValue, statusColor(session.status))
                Text(L10n.t("\(session.completedCount)/\(session.tasks.count) 完成 · \(session.maxConcurrency) 并发 · $\(String(format: "%.4f", session.spentUSD))", "\(session.completedCount)/\(session.tasks.count) done · \(session.maxConcurrency) concurrent · $\(String(format: "%.4f", session.spentUSD))") + (session.budgetUSD.map { String(format: " / $%.2f", $0) } ?? ""))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if session.tasks.contains(where: { $0.status == .completed }) {
                    Button {
                        Task { await loadReviews(for: session) }
                    } label: {
                        HStack(spacing: 3) {
                            if isReviewing { ProgressView().controlSize(.mini) }
                            Text(isReviewing ? L10n.t("审查中…", "Reviewing…") : (reviews.isEmpty ? L10n.t("审查", "Review") : L10n.t("重新审查", "Review again")))
                        }
                    }
                    .controlSize(.small)
                    .help(L10n.t("后台运行 git diff / merge-tree 审查改动与冲突;不修改工作区", "Runs git diff / merge-tree in the background to review changes and conflicts; does not modify the workspace"))
                    .disabled(isReviewing)
                }
                if active || session.status == .running || session.status == .prepared {
                    Button(L10n.t("暂停", "Pause")) { Task { await state.pauseTeam(session.id) } }.controlSize(.small)
                }
                if active && session.paused {
                    Button(L10n.t("恢复", "Resume")) { Task { await state.resumeTeam(session.id) } }.controlSize(.small)
                }
                if active || session.status == .running || session.status == .paused || session.status == .prepared {
                    Button(L10n.t("取消", "Cancel"), role: .destructive) { Task { await state.cancelTeam(session.id) } }.controlSize(.small)
                }
            }
            Text(session.workspace + " · base " + session.baseBranch)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .textSelection(.enabled)
            ForEach(session.tasks) { task in
                taskRow(task, session: session, review: reviews.first { $0.taskID == task.id })
            }
            if session.tasks.contains(where: { $0.status == .completed }) {
                Text(L10n.t("合并前请先审查:合并要求当前检出 base 分支且已跟踪改动干净;不会自动 push。", "Review before merging: merging requires the base branch to be checked out with a clean tracked working tree; it never pushes automatically."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiveCard(padding: 0, corner: 10)
    }

    private func taskRow(_ task: TeamTask, session: TeamSession, review: TeamMergeReview?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(task.agentID).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                badge(task.status.rawValue, taskStatusColor(task.status))
                Text(task.title).font(.caption.weight(.medium)).lineLimit(1)
                Spacer()
                if let commit = task.commitHash, task.status == .completed {
                    Text("commit \(commit.prefix(8))").font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
                if task.status == .completed, let review {
                    Menu(L10n.t("合并", "Merge")) {
                        Button(L10n.t("默认(冲突则中止)", "Default (abort on conflict)")) { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .abort) } }
                        Button(L10n.t("分支优先(覆盖冲突)", "Branch wins (override conflicts)")) { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .preferBranch) } }
                        Button(L10n.t("base 优先(覆盖冲突)", "Base wins (override conflicts)")) { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .preferBase) } }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Text(task.branch).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                if let cost = task.costUSD { Text(String(format: "$%.4f", cost)) }
                if let summary = task.resultSummary, !summary.isEmpty { Text(summary.replacingOccurrences(of: "\n", with: " ").prefix(110)).lineLimit(1) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if let error = task.error {
                Text("! \(error)").font(.caption2).foregroundStyle(.red).lineLimit(2)
            }
            if let review {
                HStack(spacing: 6) {
                    Text(L10n.t("审查: \(review.aheadCommits) commits · \(review.changedFiles.count) files", "Review: \(review.aheadCommits) commits · \(review.changedFiles.count) files"))
                    if review.hasConflicts {
                        Text(L10n.t("冲突: \(review.conflictFiles.joined(separator: ", "))", "Conflicts: \(review.conflictFiles.joined(separator: ", "))")).foregroundStyle(.red)
                    } else {
                        Text(L10n.t("无冲突", "No conflicts")).foregroundStyle(.green)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func statusColor(_ status: TeamStatus) -> Color {
        switch status {
        case .completed: return .green
        case .running, .prepared: return .blue
        case .paused: return .orange
        case .failed: return .red
        case .cancelled: return .secondary
        case .budgetExhausted: return .orange
        }
    }

    private func taskStatusColor(_ status: TeamTaskStatus) -> Color {
        switch status {
        case .completed: return .green
        case .running: return .blue
        case .queued: return .secondary
        case .failed: return .red
        case .cancelled: return .secondary
        case .skippedBudget: return .orange
        }
    }
}
