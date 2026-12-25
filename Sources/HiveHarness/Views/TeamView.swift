import SwiftUI
import HiveHarnessCore

/// N12b: App 团队面板 — 用当前预测任务面板创建 worktree 团队,查看/暂停/恢复/取消/审查/合并。
struct TeamView: View {
    @Environment(AppState.self) private var state
    @State private var goal: String = ""
    @State private var concurrency: Int = 2
    @State private var budgetText: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("worktree 并行团队")
                            .font(.title2.weight(.bold))
                        Text("用当前预测任务面板创建团队:每个任务一个独立 worktree/分支 + sandbox Agent;并发 2–4;可暂停/恢复/取消、审查与合并。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await state.refreshTeams() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                }

                if let message = state.teamMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }

                createSection
                if !state.teamSessions.isEmpty {
                    ForEach(state.teamSessions) { session in
                        teamRow(session)
                    }
                } else {
                    Text("还没有团队会话。用上面的任务计划创建,或 CLI: hive team run --workspace <git-repo> --task …")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hiveCard(padding: 0, corner: 10)
                }

                Text("""
                说明:
                • 团队任务来自当前会话「预测任务面板」中未完成项(最多 4 个);任务标题与计划条目一致,执行中会回写计划状态(排队→待办/运行→进行中/完成→已完成);用户自己添加的其它条目不被改动。
                • 每个 agent 在自己的 worktree 中自动提交改动;不自动合并/推送。合并前用「审查」查看改动文件/冲突;默认冲突则 abort,可显式选择「分支优先/base 优先」覆盖。
                • 当前工作区必须是 Git 仓库;团队任务/工位持久化在 teams/。
                • 暂停只阻止新任务启动(运行中的任务会完成);恢复后继续排队任务;取消会取消排队任务。
                """)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(4)
        }
        .onAppear {
            if goal.isEmpty { goal = state.teamDefaultGoal }
            Task { await state.refreshTeams() }
        }
    }

    private var createSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("用当前任务计划创建团队").font(.headline)
                Spacer()
                Text("\(state.teamPlanCandidates.count) 个未完成任务" + (state.teamPlanCandidates.count > 4 ? "(取前 4 个)" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !state.isTeamWorkspaceGitRepo {
                Text("当前工作区不是 Git 仓库:worktree 团队不可用。请先在当前工作区 git init(或切换 Git 工作区)。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if state.teamPlanCandidates.isEmpty {
                Text("预测任务面板没有未完成任务。先在聊天里创建任务计划(或让 Agent 用 todowrite 建任务),再回来创建团队。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(state.teamPlanCandidates.prefix(4)) { item in
                        Text("• \(item.content)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            TextField("团队目标(可选;默认最近一条用户消息)", text: $goal)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                Picker("并发", selection: $concurrency) {
                    Text("2 agents").tag(2)
                    Text("3 agents").tag(3)
                    Text("4 agents").tag(4)
                }
                .pickerStyle(.segmented)
                .frame(width: 230)
                TextField("软预算 USD(可选)", text: $budgetText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                Button {
                    let budget = Double(budgetText.trimmingCharacters(in: .whitespacesAndNewlines))
                    Task {
                        await state.startTeamFromPlan(goal: goal, maxConcurrency: concurrency, budgetUSD: budget)
                    }
                } label: {
                    Label("创建团队并运行", systemImage: "person.3.fill")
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
        let reviews = state.teamReviews(for: session)
        let active = state.teamRunningIDs.contains(session.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(session.id).font(.callout.weight(.semibold)).lineLimit(1)
                badge(session.status.rawValue, statusColor(session.status))
                Text("\(session.completedCount)/\(session.tasks.count) 完成 · \(session.maxConcurrency) 并发 · $\(String(format: "%.4f", session.spentUSD))" + (session.budgetUSD.map { String(format: " / $%.2f", $0) } ?? ""))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if active || session.status == .running || session.status == .prepared {
                    Button("暂停") { Task { await state.pauseTeam(session.id) } }.controlSize(.small)
                }
                if active && session.paused {
                    Button("恢复") { Task { await state.resumeTeam(session.id) } }.controlSize(.small)
                }
                if active || session.status == .running || session.status == .paused || session.status == .prepared {
                    Button("取消", role: .destructive) { Task { await state.cancelTeam(session.id) } }.controlSize(.small)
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
                Text("合并前请先审查:合并要求当前检出 base 分支且已跟踪改动干净;不会自动 push。")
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
                    Menu("合并") {
                        Button("默认(冲突则中止)") { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .abort) } }
                        Button("分支优先(覆盖冲突)") { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .preferBranch) } }
                        Button("base 优先(覆盖冲突)") { Task { await state.mergeTeamTask(teamID: session.id, taskID: task.id, strategy: .preferBase) } }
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
                    Text("审查: \(review.aheadCommits) commits · \(review.changedFiles.count) files")
                    if review.hasConflicts {
                        Text("冲突: \(review.conflictFiles.joined(separator: ", "))").foregroundStyle(.red)
                    } else {
                        Text("无冲突").foregroundStyle(.green)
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
