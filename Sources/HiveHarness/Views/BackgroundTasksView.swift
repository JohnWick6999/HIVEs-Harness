import SwiftUI
import HiveHarnessCore

/// 后台任务面板:查看状态、结果与取消。
struct AgentBackgroundTasksView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var expanded: String?
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HiveMark(size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("后台任务", "Background tasks")).font(.headline)
                    Text(L10n.t("持久任务台账 · 只读子代理 · 重启后可手动重试", "Persistent task ledger · read-only subagents · retry manually after restart"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(L10n.t("\(state.backgroundTasks.count) 个", "\(state.backgroundTasks.count) tasks"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if state.backgroundTasks.contains(where: { $0.status != .running && $0.status != .queued }) {
                    Button(L10n.t("清理已结束", "Clear finished")) { confirmClear = true }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            .padding(14)
            Rectangle().fill(HiveTheme.hairline).frame(height: 1)

            if state.backgroundTasks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.play")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(L10n.t("暂无后台任务", "No background tasks yet"))
                        .font(.headline)
                    Text(L10n.t("让 Agent 启动一个长调研,它会出现在这里。", "Ask the Agent to start a long research task and it will show up here."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        ForEach(state.backgroundTasks) { task in
                            taskRow(task)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(width: 760, height: 600)
        .background(HiveBackground())
        .tint(HiveTheme.amberDeep)
        .confirmationDialog(
            L10n.t("清理已结束的后台任务？", "Clear finished background tasks?"),
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button(L10n.t("清理", "Clear"), role: .destructive) {
                state.clearFinishedBackgroundTasks()
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.t("只删除已完成、失败、取消或中断的任务记录；运行中的任务保留。", "Only completed, failed, cancelled, or interrupted task records are removed; running tasks are kept."))
        }
    }

    private func taskRow(_ task: AgentBackgroundTask) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: statusIcon(task.status))
                    .foregroundStyle(statusColor(task.status))
                Text(task.title)
                    .font(.callout.weight(.medium))
                Text(task.status.uiTitle)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(statusColor(task.status).opacity(0.12), in: Capsule())
                    .foregroundStyle(statusColor(task.status))
                Spacer()
                if task.attempts > 1 {
                    Text(L10n.t("第 \(task.attempts) 次", "Attempt \(task.attempts)"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(task.createdAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if task.status == .running {
                    Button(L10n.t("取消", "Cancel")) { state.cancelAgentBackgroundTask(task.id) }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
                } else if task.status == .failed || task.status == .interrupted || task.status == .cancelled {
                    Button(L10n.t("重试", "Retry")) { state.retryAgentBackgroundTask(task.id) }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(HiveTheme.amberDeep)
                }
            }
            Text(task.prompt)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(expanded == task.id ? nil : 2)
            if let result = task.result, !result.isEmpty {
                Text(result)
                    .font(.caption)
                    .textSelection(.enabled)
                    .lineLimit(expanded == task.id ? nil : 4)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(HiveTheme.card, in: RoundedRectangle(cornerRadius: 8))
            }
            if let error = task.error, !error.isEmpty, task.result == nil {
                Text(L10n.coreMessage(error))
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            HStack {
                if task.result != nil || expanded == task.id {
                    Button(expanded == task.id ? L10n.t("收起", "Collapse") : L10n.t("展开", "Expand")) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            expanded = expanded == task.id ? nil : task.id
                        }
                    }
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(HiveTheme.amberDeep)
                }
                Spacer()
                if let finished = task.finishedAt {
                    let prefix: String = {
                        switch task.status {
                        case .completed: return L10n.t("完成于", "Completed at")
                        case .failed: return L10n.t("失败于", "Failed at")
                        case .cancelled: return L10n.t("取消于", "Cancelled at")
                        case .interrupted: return L10n.t("中断于", "Interrupted at")
                        default: return L10n.t("结束于", "Ended at")
                        }
                    }()
                    Text("\(prefix) \(finished.hiveFormatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(11)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(HiveTheme.hairline, lineWidth: 1)
        )
    }

    private func statusIcon(_ status: AgentBackgroundTaskStatus) -> String {
        switch status {
        case .queued: return "clock"
        case .running: return "circle.dotted"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "slash.circle"
        case .interrupted: return "exclamationmark.circle.fill"
        }
    }

    private func statusColor(_ status: AgentBackgroundTaskStatus) -> Color {
        switch status {
        case .queued: return .secondary
        case .running: return .orange
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        case .interrupted: return .orange
        }
    }
}
