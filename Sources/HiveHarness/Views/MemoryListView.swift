import SwiftUI
import HiveHarnessCore

/// 长期记忆管理:查看 / 新增 / 删除(按当前人格过滤)
struct MemoryListView: View {
    @Environment(AppState.self) private var state
    @State private var newMemory = ""
    @State private var editing: MemoryItem?
    @State private var showArchived = false
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(L10n.t("新增长期记忆…(Enter 添加)", "Add a long-term memory… (Enter to add)"), text: $newMemory)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button(L10n.t("添加", "Add")) { add() }
                    .disabled(newMemory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.t("搜索当前人格的记忆…", "Search memories for this persona…"), text: $query)
                    .textFieldStyle(.roundedBorder)
                if !query.isEmpty {
                    Button(L10n.t("清除", "Clear")) { query = "" }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !filteredPending.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down")
                            .foregroundStyle(.orange)
                        Text(L10n.t("待复核 \(filteredPending.count)", "Pending review \(filteredPending.count)"))
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text(L10n.t("自动捕获不会进入上下文,采纳后才生效", "Auto-captured memories do not enter context until accepted"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filteredPending) { memory in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(memory.content)
                                    .font(.caption)
                                    .textSelection(.enabled)
                                HStack(spacing: 8) {
                                    Text(sourceLabel(memory.sourceKind))
                                    if let thread = memory.sourceThread, !thread.isEmpty {
                                        Text(L10n.t("会话 \(thread.prefix(12))", "Session \(thread.prefix(12))"))
                                    }
                                    Text(L10n.t("置信 \(Int(memory.confidence * 100))%", "Confidence \(Int(memory.confidence * 100))%"))
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            Spacer(minLength: 4)
                            Button(L10n.t("采纳", "Accept")) { state.approveMemory(memory) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .help(L10n.t("采纳后才参与模型检索注入", "Only accepted memories are retrieved and injected into the model"))
                            Button(L10n.t("忽略", "Ignore")) { state.rejectMemory(memory) }
                                .buttonStyle(.plain)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .help(L10n.t("删除这条待复核记忆", "Delete this pending memory"))
                        }
                        .padding(8)
                        .hiveCard(padding: 0, corner: 8)
                    }
                }
            }

            if !trimmedQuery.isEmpty && filteredPending.isEmpty && filteredActive.isEmpty && filteredArchived.isEmpty {
                Text(L10n.t("没有匹配「\(trimmedQuery)」的记忆", "No memories matching “\(trimmedQuery)”"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else if state.memories.isEmpty && state.pendingMemories.isEmpty && state.archivedMemories.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "brain")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text(L10n.t("暂无长期记忆", "No long-term memories yet"))
                        .font(.headline)
                    Text(L10n.t("聊天时超过 12 字的消息会先进入待复核,也可以手动添加已启用记忆。", "Messages longer than 12 characters in chat first go to pending review; you can also add active memories manually."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredActive.isEmpty && filteredPending.isEmpty {
                Text(L10n.t("暂无已采纳记忆;采纳上方条目后才会注入上下文。", "No accepted memories yet; accept items above before they are injected into context."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                List {
                    ForEach(filteredActive) { memory in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(memory.content)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 8) {
                                    Text(sourceLabel(memory.sourceKind))
                                    if let thread = memory.sourceThread, !thread.isEmpty {
                                        Text(L10n.t("会话 \(thread.prefix(12))", "Session \(thread.prefix(12))"))
                                    }
                                    Text(L10n.t("置信 \(Int(memory.confidence * 100))%", "Confidence \(Int(memory.confidence * 100))%"))
                                    if memory.useCount > 0 {
                                        Text(L10n.t("检索 \(memory.useCount) 次", "Retrieved \(memory.useCount)×"))
                                    }
                                    if let last = memory.lastUsedAt, !last.isEmpty {
                                        Text(L10n.t("最近 \(last.prefix(16))", "Last \(last.prefix(16))"))
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            Text(String(memory.createdAt.prefix(16)))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize()
                            Button {
                                editing = memory
                            } label: {
                                Image(systemName: "pencil")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("编辑这条记忆", "Edit this memory"))
                            Button {
                                state.archiveMemory(memory)
                            } label: {
                                Image(systemName: "archivebox")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("归档记忆:不删除,不再参与检索/上下文,可恢复", "Archive memory: keep it, exclude it from retrieval/context, and restore later"))
                            Button {
                                state.deleteMemory(memory)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("删除这条记忆", "Delete this memory"))
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !filteredArchived.isEmpty {
                DisclosureGroup(isExpanded: $showArchived) {
                    ForEach(filteredArchived) { memory in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(memory.content)
                                    .font(.caption)
                                    .textSelection(.enabled)
                                HStack(spacing: 8) {
                                    Text(sourceLabel(memory.sourceKind))
                                    Text(L10n.t("置信 \(Int(memory.confidence * 100))%", "Confidence \(Int(memory.confidence * 100))%"))
                                    if memory.useCount > 0 { Text(L10n.t("检索 \(memory.useCount) 次", "Retrieved \(memory.useCount)×")) }
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            Spacer(minLength: 4)
                            Button(L10n.t("恢复", "Restore")) { state.restoreMemory(memory) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help(L10n.t("恢复为 active,重新参与检索", "Restore to active so it is retrieved again"))
                            Button {
                                state.deleteMemory(memory)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("彻底删除这条记忆", "Permanently delete this memory"))
                        }
                        .padding(.vertical, 2)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "archivebox")
                            .foregroundStyle(.secondary)
                        Text(L10n.t("已归档 \(filteredArchived.count)", "Archived \(filteredArchived.count)"))
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text(L10n.t("不参与检索/上下文,可恢复", "Excluded from retrieval/context; can be restored"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding()
        .sheet(item: $editing) { memory in
            MemoryEditView(memory: memory) { content, confidence in
                state.updateMemory(memory, content: content, confidence: confidence)
            }
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matches(_ memory: MemoryItem) -> Bool {
        guard !trimmedQuery.isEmpty else { return true }
        return memory.content.localizedCaseInsensitiveContains(trimmedQuery)
    }

    private var filteredPending: [MemoryItem] { state.pendingMemories.filter(matches) }
    private var filteredActive: [MemoryItem] { state.memories.filter(matches) }
    private var filteredArchived: [MemoryItem] { state.archivedMemories.filter(matches) }

    private func add() {
        state.addMemory(newMemory)
        newMemory = ""
    }

    private func sourceLabel(_ kind: String) -> String {
        switch kind {
        case "auto": return L10n.t("自动记录", "Auto-recorded")
        case "tool": return L10n.t("工具写入", "Tool-written")
        default: return L10n.t("手动添加", "Added manually")
        }
    }
}

private struct MemoryEditView: View {
    let memory: MemoryItem
    let onSave: (String, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var content: String
    @State private var confidence: Double

    init(memory: MemoryItem, onSave: @escaping (String, Double) -> Void) {
        self.memory = memory
        self.onSave = onSave
        _content = State(initialValue: memory.content)
        _confidence = State(initialValue: memory.confidence)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("编辑记忆", "Edit memory")).font(.headline)
                Spacer()
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            TextEditor(text: $content)
                .font(.body)
                .frame(minHeight: 180)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary, lineWidth: 1)
                )
            HStack(spacing: 10) {
                Text(L10n.t("置信度", "Confidence")).font(.caption)
                Slider(value: $confidence, in: 0...1, step: 0.05)
                Text("\(Int(confidence * 100))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
            }
            if let source = memory.sourceKind as String? {
                Text(L10n.t("来源: \(sourceLabel(source))", "Source: \(sourceLabel(source))"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(L10n.t("取消", "Cancel")) { dismiss() }
                Button(L10n.t("保存", "Save")) {
                    onSave(content, confidence)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 380)
    }

    private func sourceLabel(_ kind: String) -> String {
        switch kind {
        case "auto": return L10n.t("自动记录", "Auto-recorded")
        case "tool": return L10n.t("工具写入", "Tool-written")
        default: return L10n.t("手动添加", "Added manually")
        }
    }
}
