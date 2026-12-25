import SwiftUI
import HiveHarnessCore

/// 预测任务面板:按预计轮次分组展示当前/下一轮/后续任务,
/// 支持运行中由用户实时增删改,agent 继续通过 todowrite 自动更新。
struct TaskForecastPanel: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage

    private func tr(_ zh: String, _ en: String) -> String { L10n.t(zh, en, language: appLanguage) }

    private func roundLabel(_ round: Int?) -> String {
        let value = round ?? 1
        switch value {
        case 1: return tr("本轮", "This round")
        case 2: return tr("下一轮", "Next round")
        case 3: return tr("再下一轮", "Round after next")
        default: return tr("第 \(value) 轮", "Round \(value)")
        }
    }
    /// true:嵌入 header 任务看板 popover,始终展示展开卡片(含添加任务);false:右上角胶囊/展开卡片模式。
    let forceExpanded: Bool
    // collapsedByDefault=true 表示初始收起为小胶囊,而不是初始展开卡片。
    @State private var expanded = false

    init(forceExpanded: Bool = false) {
        self.forceExpanded = forceExpanded
    }
    @State private var editingID: UUID?
    @State private var editingText = ""
    @State private var adding = false
    @State private var showArchived = false
    @State private var newContent = ""
    @State private var newRound = 1

    private let roundOptions = Array(1...8)

    /// 隐藏已取消项(保留完成/待办/进行中),避免历史取消任务把卡片塞满。
    private var visibleItems: [TaskItem] {
        TaskPanelPolicy.visibleItems(state.taskPlan.items)
    }

    private var progressText: String {
        let done = visibleItems.filter { $0.status == .completed }.count
        return "\(done)/\(visibleItems.count)"
    }

    private var groups: [(round: Int, items: [TaskItem])] {
        let grouped = Dictionary(grouping: visibleItems, by: { $0.round ?? 1 })
        return grouped.keys.sorted().map { round in
            (round, grouped[round] ?? [])
        }
    }

    private var currentCount: Int { visibleItems.filter { ($0.round ?? 1) == 1 }.count }
    private var nextCount: Int { visibleItems.filter { ($0.round ?? 1) == 2 }.count }
    private var laterCount: Int { visibleItems.filter { ($0.round ?? 1) > 2 }.count }
    private var defaultNewRound: Int { visibleItems.isEmpty ? 1 : 2 }

    private var shouldShow: Bool {
        TaskPanelPolicy.shouldShow(items: state.taskPlan.items, isBusy: state.isBusy)
    }

    private var isScrollable: Bool {
        TaskPanelPolicy.isScrollable(taskCount: visibleItems.count)
    }

    private var bodyMaxHeight: CGFloat? {
        TaskPanelPolicy.effectiveBodyHeight(taskCount: visibleItems.count).map { CGFloat($0) }
    }

    private var focusItem: TaskItem? {
        TaskPanelPolicy.focusItem(items: visibleItems)
    }

    var body: some View {
        Group {
            if forceExpanded {
                expandedCard
            } else if shouldShow {
                if expanded {
                    expandedCard
                } else {
                    collapsedPill
                }
            }
        }
        .animation(.easeInOut(duration: 0.16), value: expanded)
        .onChange(of: shouldShow) { _, show in
            if !show {
                expanded = false
                adding = false
                editingID = nil
            }
        }
        .onChange(of: state.currentThreadID) { _, _ in
            expanded = false
            adding = false
            editingID = nil
        }
    }

    /// 默认态:右上角小胶囊,不占顶部布局、不遮挡正文;仅有任务时出现。
    private var collapsedPill: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) { expanded = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checklist")
                    .font(.caption2)
                    .foregroundStyle(HiveTheme.amberDeep)
                Text(progressText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                if let focus = focusItem {
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(focus.content)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 118, alignment: .leading)
                }
                Image(systemName: "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .hiveGlass(corner: 999, tint: HiveTheme.amber.opacity(0.06), interactive: true)
        }
        .buttonStyle(.plain)
        .help(tr("展开任务面板(\(visibleItems.count) 项)", "Expand task panel (\(visibleItems.count) items)"))
        .accessibilityLabel(tr("任务面板", "Task panel") + " \(progressText)")
    }

    private var taskGroups: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups, id: \.round) { group in
                roundSection(round: group.round, items: group.items)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 点击胶囊后展开的紧凑悬浮卡片:固定窄宽、任务多时内部滚动,不再占满顶部。
    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            compactHeader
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
                    Button(tr("保留我的", "Keep mine")) { state.resolveTaskPlanConflict(keepMine: true) }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                    Button(tr("采用最新", "Take latest")) { state.resolveTaskPlanConflict(keepMine: false) }
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            } else if let error = state.errorMessage, (error.contains("任务面板") || error.contains("Task panel")) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button(tr("刷新", "Refresh")) { state.reloadTaskPlan() }
                        .buttonStyle(.plain)
                        .font(.caption2)
                }
                .padding(.vertical, 2)
            }
            if visibleItems.isEmpty {
                Text(tr("还没有预测任务。添加本轮或接下来几轮要完成的任务,agent 执行时会读取。", "No forecast tasks yet. Add tasks for this or upcoming rounds; the agent reads them while working."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isScrollable {
                // 注意:popover 内的 ScrollView 没有固有高度,只用 maxHeight 会在 >2 项时塌缩到最小高度;
                // 这里显式给到上限高度(208pt),保证滚动区可见、多任务可浏览。
                ScrollView {
                    taskGroups
                }
                .frame(height: bodyMaxHeight)
                .scrollIndicators(.automatic)
            } else {
                taskGroups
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
                    Label(tr("添加任务", "Add task"), systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(HiveTheme.amberDeep)
                .help(tr("手动添加一个预测任务;agent 会在下一模型步骤读取", "Add a forecast task manually; the agent reads it at the next model step"))
            }
        }
        .padding(10)
        .frame(width: CGFloat(TaskPanelPolicy.maxWidth), alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.94 : 0.97))
        )
        .hiveCard(padding: 0, corner: 12)
        .shadow(color: Color.black.opacity(0.20), radius: 16, x: 0, y: 6)
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                showArchived.toggle()
            } label: {
                Label(tr("已归档", "Archived") + " \(state.taskPlan.archived.count)", systemImage: showArchived ? "chevron.up" : "chevron.down")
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

    private var compactHeader: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expanded = false }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.caption2)
                        .foregroundStyle(HiveTheme.amberDeep)
                    Text(tr("任务", "Tasks"))
                        .font(.caption.weight(.semibold))
                    Text(progressText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.up")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("收起", "Collapse"))

            Spacer(minLength: 4)

            if let error = state.errorMessage, (error.contains("任务面板") || error.contains("Task panel")) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .help(error)
            }
            if state.isBusy {
                Image(systemName: "pencil")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help(tr("执行中可编辑任务", "Tasks can be edited while running"))
            }
            if !state.taskPlan.items.isEmpty {
                Menu {
                    Button {
                        state.completeAllTaskPlanItems()
                    } label: {
                        Label(tr("全部完成", "Complete all"), systemImage: "checkmark.circle")
                    }
                    Button(role: .destructive) {
                        state.cancelAllTaskPlanItems()
                    } label: {
                        Label(tr("全部取消", "Cancel all"), systemImage: "xmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(tr("批量修改未结束任务", "Bulk edit unfinished tasks"))
            }
            Button {
                newRound = defaultNewRound
                newContent = ""
                adding = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(HiveTheme.amberDeep)
            }
            .buttonStyle(.plain)
            .help(tr("添加预测任务", "Add forecast task"))
        }
    }

    private func roundSection(round: Int, items: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(roundLabel(round))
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
        HStack(alignment: .top, spacing: 7) {
            statusMenu(item)
                .padding(.top, 1)
            if editingID == item.id {
                TextField(tr("任务内容", "Task content"), text: $editingText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit { saveEdit(item) }
                Button(tr("保存", "Save")) { saveEdit(item) }
                    .buttonStyle(.plain)
                    .font(.caption)
                Button(tr("取消", "Cancel")) { editingID = nil }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.content)
                        .font(.caption)
                        .strikethrough(item.status == .completed, color: .secondary)
                        .foregroundStyle(item.status == .completed ? .secondary : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    HStack(spacing: 5) {
                        if item.origin == .user {
                            Image(systemName: "person.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.secondary)
                                .help(tr("用户编辑的任务;agent 不会覆盖或删除", "User-added/edited task; the agent will not overwrite or delete it"))
                        }
                        if item.status == .inProgress {
                            Text(tr("进行中", "In progress"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(HiveTheme.amberDeep)
                        }
                        if item.priority == .high {
                            Text(tr("高优先级", "High priority"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 2)
                priorityMenu(item)
                    .padding(.top, 1)
                Button {
                    editingID = item.id
                    editingText = item.content
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("编辑任务内容", "Edit task content"))
                rowActionMenu(item)
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
    }

    /// 行内只保留高频操作;优先级/轮次/移动/状态/删除收敛到「更多」菜单,避免挤坏标题。
    private func rowActionMenu(_ item: TaskItem) -> some View {
        Menu {
            Menu(L10n.t("状态", "Status")) {
                ForEach(TaskStatus.allCases, id: \.self) { status in
                    Button {
                        state.setTaskPlanStatus(item.id, status: status)
                    } label: {
                        Label(statusTitle(status), systemImage: statusIcon(status))
                    }
                }
            }
            Menu(L10n.t("优先级", "Priority")) {
                ForEach(TaskPriority.allCases, id: \.self) { priority in
                    Button {
                        state.setTaskPlanPriority(item.id, priority: priority)
                    } label: {
                        Label(priorityTitle(priority), systemImage: priorityIcon(priority))
                    }
                }
            }
            Menu(L10n.t("预计轮次", "Expected round")) {
                ForEach(roundOptions, id: \.self) { round in
                    Button(roundLabel(round)) {
                        state.setTaskPlanRound(item.id, round: round)
                    }
                }
            }
            Divider()
            Button(tr("上移", "Move up")) { state.moveTaskPlanItem(item.id, direction: -1) }
            Button(tr("下移", "Move down")) { state.moveTaskPlanItem(item.id, direction: 1) }
            Divider()
            Button(tr("删除任务", "Delete task"), role: .destructive) { state.deleteTaskPlanItem(item.id) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(tr("更多操作", "More actions"))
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
        .help(tr("修改任务状态", "Change task status"))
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
        .help(tr("修改优先级", "Change priority"))
    }

    private func roundMenu(_ item: TaskItem) -> some View {
        Menu {
            ForEach(roundOptions, id: \.self) { round in
                Button {
                    state.setTaskPlanRound(item.id, round: round)
                } label: {
                    Text(roundLabel(round))
                }
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "calendar")
                Text(roundLabel(item.round))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(tr("修改预计轮次", "Change planned round"))
    }

    private var addRow: some View {
        HStack(spacing: 6) {
            TextField(L10n.t("任务内容", "Task content"), text: $newContent)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .onSubmit { saveNew() }
            Menu {
                ForEach(roundOptions, id: \.self) { round in
                    Button(roundLabel(round)) { newRound = round }
                }
            } label: {
                Text(roundLabel(newRound))
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button(tr("添加", "Add")) { saveNew() }
                .buttonStyle(.plain)
                .font(.caption)
                .disabled(newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(L10n.t("取消", "Cancel")) {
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
        case .high: return L10n.t("高优先级", "High priority")
        case .medium: return L10n.t("中优先级", "Medium priority")
        case .low: return L10n.t("低优先级", "Low priority")
        }
    }

    private func statusTitle(_ status: TaskStatus) -> String {
        switch status {
        case .pending: return L10n.t("待办", "To do")
        case .inProgress: return L10n.t("进行中", "In progress")
        case .completed: return L10n.t("已完成", "Completed")
        case .cancelled: return L10n.t("已取消", "Cancelled")
        }
    }
}
