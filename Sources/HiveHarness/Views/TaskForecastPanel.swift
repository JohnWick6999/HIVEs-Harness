import SwiftUI
import HiveHarnessCore

/// 预测任务面板:按预计轮次分组展示当前/下一轮/后续任务,
/// 支持运行中由用户实时增删改,agent 继续通过 todowrite 自动更新。
struct TaskForecastPanel: View {
    @Environment(AppState.self) private var state
    @State private var expanded = true
    @State private var editingID: UUID?
    @State private var editingText = ""
    @State private var adding = false
    @State private var showArchived = false
    @State private var newContent = ""
    @State private var newRound = 1

    private let roundOptions = Array(1...8)

    private var groups: [(round: Int, items: [TaskItem])] {
        let grouped = Dictionary(grouping: state.taskPlan.items, by: { $0.round ?? 1 })
        return grouped.keys.sorted().map { round in
            (round, grouped[round] ?? [])
        }
    }

    private var currentCount: Int { state.taskPlan.items.filter { ($0.round ?? 1) == 1 }.count }
    private var nextCount: Int { state.taskPlan.items.filter { ($0.round ?? 1) == 2 }.count }
    private var laterCount: Int { state.taskPlan.items.filter { ($0.round ?? 1) > 2 }.count }
    private var defaultNewRound: Int { state.taskPlan.items.isEmpty ? 1 : 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if let conflict = state.taskPlanConflictMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(conflict)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("保留我的") { state.resolveTaskPlanConflict(keepMine: true) }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                    Button("采用最新") { state.resolveTaskPlanConflict(keepMine: false) }
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 3)
            } else if let error = state.errorMessage, error.contains("任务面板") {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("刷新") { state.reloadTaskPlan() }
                        .buttonStyle(.plain)
                        .font(.caption2)
                }
                .padding(.vertical, 3)
            }
            if expanded {
                if state.taskPlan.items.isEmpty {
                    Text("还没有预测任务。添加本轮或接下来几轮要完成的任务,agent 执行时会读取。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(groups, id: \.round) { group in
                                roundSection(round: group.round, items: group.items)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 240)
                    .scrollIndicators(.hidden)
                }
                if !state.taskPlan.archived.isEmpty {
                    archivedSection
                }
                if adding {
                    addRow
                } else {
                    Button {
                        newRound = defaultNewRound
                        newContent = ""
                        adding = true
                    } label: {
                        Label("添加任务", systemImage: "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(HiveTheme.amberDeep)
                    .help("手动添加一个预测任务;agent 会在下一模型步骤读取")
                }
            }
        }
        .hiveCard(padding: 10, corner: 12)
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                showArchived.toggle()
            } label: {
                Label("已归档 \(state.taskPlan.archived.count)", systemImage: showArchived ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            if showArchived {
                ForEach(state.taskPlan.archived) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: item.status == .completed ? "checkmark.circle.fill" : "xmark.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(item.content)
                            .font(.caption2)
                            .strikethrough(item.status == .completed, color: .secondary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(.secondary)
                    Text("预测任务面板")
                        .font(.caption.weight(.semibold))
                    Text(state.taskPlan.progressText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            if !state.taskPlan.items.isEmpty {
                Text("本轮 \(currentCount) · 下一轮 \(nextCount) · 后续 \(laterCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("rev \(state.taskPlan.revision) · \(state.taskPlan.lastEditedBy == .user ? "用户" : "Agent")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("最近一次任务面板写回来源")
            }
            if let error = state.errorMessage, error.contains("任务面板") {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .help(error)
            }
            if state.isBusy {
                Label("执行中可编辑", systemImage: "pencil")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !state.taskPlan.items.isEmpty {
                Menu {
                    Button {
                        state.completeAllTaskPlanItems()
                    } label: {
                        Label("全部完成", systemImage: "checkmark.circle")
                    }
                    Button(role: .destructive) {
                        state.cancelAllTaskPlanItems()
                    } label: {
                        Label("全部取消", systemImage: "xmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("批量修改未结束任务")
            }
            Button {
                if !expanded { expanded = true }
                newRound = defaultNewRound
                newContent = ""
                adding = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(HiveTheme.amberDeep)
            }
            .buttonStyle(.plain)
            .help("添加预测任务")
        }
    }

    private func roundSection(round: Int, items: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(TaskItem.roundTitle(round))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(round == 1 ? HiveTheme.amberDeep : .secondary)
                Text("\(items.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
            }
            ForEach(items) { item in
                taskRow(item)
            }
        }
    }

    private func taskRow(_ item: TaskItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            statusMenu(item)
            if editingID == item.id {
                TextField("任务内容", text: $editingText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit { saveEdit(item) }
                Button("保存") { saveEdit(item) }
                    .buttonStyle(.plain)
                    .font(.caption)
                Button("取消") { editingID = nil }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(item.content)
                    .font(.caption)
                    .strikethrough(item.status == .completed, color: .secondary)
                    .foregroundStyle(item.status == .completed || item.status == .cancelled ? .secondary : .primary)
                    .textSelection(.enabled)
                if item.origin == .user {
                    Image(systemName: "person.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("用户编辑的任务;agent 不会覆盖或删除")
                }
                Spacer(minLength: 4)
                priorityMenu(item)
                Button {
                    state.moveTaskPlanItem(item.id, direction: -1)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在此轮内上移")
                Button {
                    state.moveTaskPlanItem(item.id, direction: 1)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在此轮内下移")
                roundMenu(item)
                Button {
                    editingID = item.id
                    editingText = item.content
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("编辑任务内容")
                Button {
                    state.deleteTaskPlanItem(item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("删除任务")
            }
        }
    }

    private func statusMenu(_ item: TaskItem) -> some View {
        Menu {
            ForEach(TaskStatus.allCases, id: \.self) { status in
                Button {
                    state.setTaskPlanStatus(item.id, status: status)
                } label: {
                    Label(statusTitle(status), systemImage: statusIcon(status))
                }
            }
        } label: {
            Image(systemName: statusIcon(item.status))
                .font(.caption2)
                .foregroundStyle(statusColor(item.status))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("修改任务状态")
    }

    private func priorityMenu(_ item: TaskItem) -> some View {
        Menu {
            ForEach(TaskPriority.allCases, id: \.self) { priority in
                Button {
                    state.setTaskPlanPriority(item.id, priority: priority)
                } label: {
                    Label(priorityTitle(priority), systemImage: priorityIcon(priority))
                }
            }
        } label: {
            Image(systemName: priorityIcon(item.priority))
                .font(.caption2)
                .foregroundStyle(priorityColor(item.priority))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("修改优先级")
    }

    private func roundMenu(_ item: TaskItem) -> some View {
        Menu {
            ForEach(roundOptions, id: \.self) { round in
                Button {
                    state.setTaskPlanRound(item.id, round: round)
                } label: {
                    Text(TaskItem.roundTitle(round))
                }
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "calendar")
                Text(TaskItem.roundTitle(item.round))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("修改预计轮次")
    }

    private var addRow: some View {
        HStack(spacing: 6) {
            TextField("任务内容", text: $newContent)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .onSubmit { saveNew() }
            Menu {
                ForEach(roundOptions, id: \.self) { round in
                    Button(TaskItem.roundTitle(round)) { newRound = round }
                }
            } label: {
                Text(TaskItem.roundTitle(newRound))
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button("添加") { saveNew() }
                .buttonStyle(.plain)
                .font(.caption)
                .disabled(newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消") {
                adding = false
                newContent = ""
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func saveNew() {
        let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.addTaskPlanItem(content: trimmed, round: newRound)
        newContent = ""
        adding = false
    }

    private func saveEdit(_ item: TaskItem) {
        let trimmed = editingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.editTaskPlanContent(item.id, content: trimmed)
        editingID = nil
        editingText = ""
    }

    private func statusIcon(_ status: TaskStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .inProgress: return "circle.dotted"
        case .completed: return "checkmark.circle.fill"
        case .cancelled: return "xmark.circle"
        }
    }

    private func statusColor(_ status: TaskStatus) -> Color {
        switch status {
        case .pending: return .secondary
        case .inProgress: return .accentColor
        case .completed: return .green
        case .cancelled: return .secondary
        }
    }

    private func priorityIcon(_ priority: TaskPriority) -> String {
        switch priority {
        case .high: return "flag.fill"
        case .medium: return "flag"
        case .low: return "flag.slash"
        }
    }

    private func priorityColor(_ priority: TaskPriority) -> Color {
        switch priority {
        case .high: return .orange
        case .medium: return .secondary
        case .low: return .secondary
        }
    }

    private func priorityTitle(_ priority: TaskPriority) -> String {
        switch priority {
        case .high: return "高优先级"
        case .medium: return "中优先级"
        case .low: return "低优先级"
        }
    }

    private func statusTitle(_ status: TaskStatus) -> String {
        switch status {
        case .pending: return "待办"
        case .inProgress: return "进行中"
        case .completed: return "已完成"
        case .cancelled: return "已取消"
        }
    }
}
