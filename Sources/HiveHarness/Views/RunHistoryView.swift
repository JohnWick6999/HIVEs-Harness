import AppKit
import SwiftUI
import HiveHarnessCore

/// 运行日志:可审计的模型/工具/审批/压缩事件时间线。
struct RunHistoryView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var replay: RunReplay?
    @State private var isPlaying = false
    @State private var playTask: Task<Void, Never>?
    @State private var timelineTab: TimelineTab = .events
    @State private var checkpoint: WorkspaceCheckpoint?
    @State private var checkpointMessage: String?
    @State private var checkpointError: String?
    @State private var pendingRestore: CheckpointRestoreRequest?

    private enum TimelineTab: Hashable {
        case events
        case qa
        case files
    }

    private struct CheckpointRestoreRequest: Identifiable {
        let id = UUID()
        let runID: String
        let isTurn: Bool
        let path: String?
        let title: String
    }

    private var selected: RunRecord? {
        state.runs.first { $0.id == selectedID } ?? state.runs.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text(L10n.t("运行日志", "Run history")).font(.title3.weight(.semibold))
                }
                Text("\(state.runs.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("刷新", "Refresh")) {
                    state.loadRuns()
                    if let first = state.runs.first {
                        selectedID = first.id
                        replay = RunReplay(run: first, cursor: first.events.count)
                        loadCheckpoint(for: first)
                    }
                }
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            .padding(12)
            Divider()

            if state.runs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text(L10n.t("暂无运行记录", "No runs recorded yet"))
                        .font(.headline)
                    Text(L10n.t("每次对话都会在本地记录模型、工具、审批与上下文事件。", "Every conversation records model, tool, approval, and context events locally."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List(selection: $selectedID) {
                        ForEach(state.runs) { run in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(statusColor(run.status))
                                        .frame(width: 7, height: 7)
                                    Text(run.startedAt, style: .time)
                                        .font(.caption.weight(.medium))
                                    Text(run.status.rawValue)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(run.replyPreview.isEmpty ? L10n.t("（无回复）", "(No reply)") : run.replyPreview)
                                    .font(.caption)
                                    .lineLimit(2)
                                Text(L10n.t("\(run.events.count) 事件 · \(run.model)", "\(run.events.count) events · \(run.model)"))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 3)
                            .tag(run.id)
                        }
                    }
                    .frame(minWidth: 280, idealWidth: 320)

                    if let run = selected {
                        timeline(run)
                    } else {
                        Text(L10n.t("选择一条运行记录", "Select a run"))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(width: 1_000, height: 650)
        .onAppear {
            state.loadRuns()
            if let first = state.runs.first {
                selectedID = first.id
                replay = RunReplay(run: first, cursor: first.events.count)
                loadCheckpoint(for: first)
            }
        }
        .onChange(of: selectedID) { _, _ in
            stop()
            timelineTab = .events
            checkpointMessage = nil
            checkpointError = nil
            if let run = selected {
                replay = RunReplay(run: run, cursor: run.events.count)
                loadCheckpoint(for: run)
            } else {
                replay = nil
                checkpoint = nil
            }
        }
        .onDisappear {
            stop()
        }
        .confirmationDialog(
            pendingRestore?.title ?? L10n.t("恢复检查点?", "Restore checkpoint?"),
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            presenting: pendingRestore
        ) { request in
            Button(L10n.t("恢复", "Restore")) { performRestore(request, force: false) }
            Button(L10n.t("强制恢复(覆盖之后修改)", "Force restore (overwrite later changes)"), role: .destructive) { performRestore(request, force: true) }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: { request in
            Text(L10n.t("将把工作区文件回退到本轮执行前。默认会校验文件当前内容;若本轮之后已被修改,恢复会被拒绝。强制恢复会覆盖这些后续修改。", "This rolls workspace files back to before this turn. By default the current file contents are verified; if they were modified after this turn, the restore is rejected. Forced restore overwrites those later changes."))
        }
    }

    private func loadCheckpoint(for run: RunRecord) {
        let store = WorkspaceCheckpointStore()
        checkpoint = try? store.loadCheckpoint(runID: run.id)
    }

    private func performRestore(_ request: CheckpointRestoreRequest, force: Bool) {
        let store = WorkspaceCheckpointStore()
        do {
            let report = request.isTurn
                ? try store.restoreTurn(runID: request.runID, force: force)
                : try store.restoreFile(runID: request.runID, relativePath: request.path ?? "", force: force)
            checkpointMessage = L10n.t("已恢复 \(report.restored.count) 个文件,删除 \(report.deleted.count) 个本轮新增文件", "Restored \(report.restored.count) files, deleted \(report.deleted.count) files added this turn") + (force ? L10n.t("（强制）", "(forced)") : "")
            checkpointError = nil
            checkpoint = try? store.loadCheckpoint(runID: request.runID)
        } catch {
            checkpointError = L10n.coreMessage(error.localizedDescription)
            checkpointMessage = nil
        }
        pendingRestore = nil
    }

    private func replay(for run: RunRecord) -> RunReplay {
        if let replay, replay.runID == run.id { return replay }
        return RunReplay(run: run, cursor: run.events.count)
    }

    private func resetReplay() {
        guard var current = replay else { return }
        current.reset()
        replay = current
        stop()
    }

    private func stepForward() {
        guard var current = replay else { return }
        _ = current.step()
        replay = current
        if current.isFinished { stop() }
    }

    private func stepBack() {
        guard var current = replay else { return }
        current.jump(to: current.cursor - 1)
        replay = current
        stop()
    }

    private func jumpToEnd() {
        guard var current = replay else { return }
        current.toEnd()
        replay = current
        stop()
    }

    private func togglePlay() {
        if isPlaying {
            stop()
            return
        }
        guard var current = replay else { return }
        if current.isFinished {
            current.reset()
            replay = current
        }
        isPlaying = true
        playTask?.cancel()
        playTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled, isPlaying else { break }
                stepForward()
            }
            if isPlaying { isPlaying = false }
        }
    }

    private func stop() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    private func timeline(_ run: RunRecord) -> some View {
        let active = replay(for: run)
        let qa = run.questionAnswers
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(run.id)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                    Text("\(run.persona) · \(run.model) · \(run.startedAt.hiveFormatted(date: .abbreviated, time: .standard))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("复制 JSON", "Copy JSON")) { copyJSON(run) }
            }
            .padding(10)

            HStack(spacing: 8) {
                Button { resetReplay() } label: { Image(systemName: "backward.end") }
                    .help(L10n.t("回到开头", "Go to start"))
                Button { stepBack() } label: { Image(systemName: "backward.frame") }
                    .help(L10n.t("上一步", "Previous"))
                Button { togglePlay() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                }
                .help(isPlaying ? L10n.t("暂停", "Pause") : L10n.t("播放", "Play"))
                Button { stepForward() } label: { Image(systemName: "forward.frame") }
                    .help(L10n.t("下一步", "Next"))
                Button { jumpToEnd() } label: { Image(systemName: "forward.end") }
                    .help(L10n.t("跳到结尾", "Go to end"))
                Text("\(active.cursor)/\(active.total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(L10n.t("事件回放(不执行副作用)", "Event replay (no side effects)"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if !qa.isEmpty || checkpoint != nil {
                    Picker(L10n.t("视图", "View"), selection: $timelineTab) {
                        Text(L10n.t("事件", "Events")).tag(TimelineTab.events)
                        if !qa.isEmpty { Text(L10n.t("问答 \(qa.count)", "Q&A \(qa.count)")).tag(TimelineTab.qa) }
                        if let checkpoint { Text(L10n.t("文件 \(checkpoint.entries.count)", "Files \(checkpoint.entries.count)")).tag(TimelineTab.files) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            Divider()
            if timelineTab == .files, let checkpoint {
                checkpointList(run, checkpoint: checkpoint)
            } else if !qa.isEmpty, timelineTab == .qa {
                qaList(qa)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(active.visibleEvents) { event in
                            eventRow(event)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(minWidth: 520)
    }

    private func checkpointList(_ run: RunRecord, checkpoint: WorkspaceCheckpoint) -> some View {
        let store = WorkspaceCheckpointStore()
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("文件检查点", "File checkpoint"))
                            .font(.caption.weight(.semibold))
                        Text(L10n.t("本轮共 \(checkpoint.entries.count) 个文件变更 · 快照 \(checkpoint.manifestFileCount) 个文件 · \(checkpoint.completedAt.hiveFormatted(date: .omitted, time: .standard))", "This turn changed \(checkpoint.entries.count) files · snapshot covers \(checkpoint.manifestFileCount) files · \(checkpoint.completedAt.hiveFormatted(date: .omitted, time: .standard))"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !checkpoint.entries.isEmpty {
                        Button(L10n.t("恢复整轮", "Restore whole turn")) {
                            pendingRestore = CheckpointRestoreRequest(
                                runID: run.id, isTurn: true, path: nil,
                                title: L10n.t("恢复本轮全部 \(checkpoint.entries.count) 个文件变更?", "Restore all \(checkpoint.entries.count) file changes from this turn?")
                            )
                        }
                        .disabled(checkpoint.truncated)
                        .help(checkpoint.truncated ? L10n.t("快照不完整,不能整轮恢复", "Snapshot is incomplete; cannot restore the whole turn") : L10n.t("恢复到本轮执行前;默认拒绝覆盖之后被修改的文件", "Restore to before this turn; by default refuses to overwrite files modified later"))
                    }
                    Button(L10n.t("刷新", "Refresh")) { loadCheckpoint(for: run) }
                }
                if checkpoint.truncated {
                    Text(L10n.t("本轮快照因文件数量/大小/二进制限制不完整;不建议整轮恢复,可逐文件审查。", "This turn’s snapshot is incomplete due to file count/size/binary limits; whole-turn restore is not recommended. Review files individually."))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if let checkpointMessage {
                    Text(checkpointMessage).font(.caption).foregroundStyle(.green)
                }
                if let checkpointError {
                    Text(L10n.coreMessage(checkpointError)).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                }
                if checkpoint.entries.isEmpty {
                    Text(L10n.t("本轮没有捕获到工作区文本文件变更。", "No workspace text-file changes were captured for this turn."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(checkpoint.entries) { entry in
                        checkpointEntry(entry, store: store, runID: run.id)
                    }
                }
            }
            .padding(12)
        }
    }

    private func checkpointEntry(_ entry: WorkspaceCheckpointEntry, store: WorkspaceCheckpointStore, runID: String) -> some View {
        let before = store.content(hash: entry.beforeHash) ?? ""
        let after = store.content(hash: entry.afterHash) ?? ""
        let change = FileChange(path: entry.relativePath, oldText: entry.beforeHash == nil ? nil : before, newText: after, language: URL(fileURLWithPath: entry.relativePath).pathExtension)
        let diff = change.diff
        let visibleDiff = Array(diff.prefix(40))
        let kindColor: Color = entry.isAdded ? .green : (entry.isDeleted ? .red : .orange)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Text(entry.changeKind)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(kindColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(kindColor.opacity(0.12), in: Capsule())
                Text(entry.relativePath)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                Spacer()
                if !entry.isAdded { Text("+\(change.addedLines)").font(.caption2).foregroundStyle(.green) }
                if !entry.isDeleted { Text("−\(change.removedLines)").font(.caption2).foregroundStyle(.red) }
                Button(L10n.t("恢复此文件", "Restore this file")) {
                    pendingRestore = CheckpointRestoreRequest(
                        runID: runID, isTurn: false, path: entry.relativePath,
                        title: L10n.t("恢复 \(entry.relativePath) 到本轮执行前?", "Restore \(entry.relativePath) to before this turn?")
                    )
                }
                .controlSize(.small)
            }
            if !visibleDiff.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(visibleDiff) { line in
                        Text((line.kind == .added ? "+ " : line.kind == .removed ? "− " : "  ") + line.text)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(line.kind == .added ? .green : (line.kind == .removed ? .red : .secondary))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if diff.count > visibleDiff.count {
                        Text(L10n.t("… 其余 \(diff.count - visibleDiff.count) 行 diff", "… \(diff.count - visibleDiff.count) more diff lines"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(7)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(9)
        .hiveCard(padding: 0, corner: 10)
    }

    private func qaList(_ items: [RunQuestionAnswer]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 7) {
                            qaBadge(L10n.t("问", "Q"), color: HiveTheme.amberDeep)
                            Text(item.askedAt, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            if let answeredAt = item.answeredAt {
                                Text(L10n.t("答于 \(answeredAt.hiveFormatted(date: .omitted, time: .shortened))", "Answered at \(answeredAt.hiveFormatted(date: .omitted, time: .shortened))"))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        Text(item.question)
                            .font(.callout.weight(.medium))
                            .textSelection(.enabled)
                        if !item.context.isEmpty {
                            Text(item.context)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        Divider()
                        HStack(alignment: .top, spacing: 7) {
                            qaBadge(L10n.t("答", "A"), color: .green)
                            Text(item.answer ?? L10n.t("未回答(用户跳过或运行中断)", "Unanswered (user skipped or run interrupted)"))
                                .font(.callout)
                                .foregroundStyle(item.answer == nil ? .secondary : .primary)
                                .textSelection(.enabled)
                        }
                    }
                    .hiveCard(padding: 11, corner: 12)
                }
            }
            .padding(12)
        }
    }

    private func qaBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func eventRow(_ event: RunEvent) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon(event.kind))
                .font(.caption)
                .foregroundStyle(color(event.kind))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(L10n.runEventTitle(event.title))
                        .font(.caption.weight(.semibold))
                    if let duration = event.durationMs {
                        Text("\(duration)ms")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let ok = event.ok, !ok {
                        Text(L10n.t("失败", "Failed"))
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                    Spacer()
                    Text(event.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if !event.detail.isEmpty {
                    Text(L10n.runEventDetail(event.detail))
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(event.kind == .tool ? 10 : 24)
                        .foregroundStyle(.secondary)
                }
                if !event.metadata.isEmpty {
                    Text(event.metadata.sorted { $0.key < $1.key }
                        .map { "\($0.key)=\($0.value)" }
                        .joined(separator: "  "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    private func statusColor(_ status: RunStatus) -> Color {
        switch status {
        case .running: return .orange
        case .completed: return .green
        case .failed: return .red
        case .interrupted: return .orange
        }
    }

    private func icon(_ kind: RunEventKind) -> String {
        switch kind {
        case .started: return "play.circle"
        case .model: return "cpu"
        case .tool: return "wrench.and.screwdriver"
        case .approval: return "hand.raised"
        case .question: return "questionmark.bubble"
        case .answer: return "checkmark.bubble"
        case .plan: return "checklist"
        case .context: return "gauge"
        case .hook: return "bolt"
        case .diagnostic: return "stethoscope"
        case .cost: return "dollarsign.circle"
        case .finished: return "checkmark.circle"
        case .error: return "exclamationmark.triangle"
        }
    }

    private func color(_ kind: RunEventKind) -> Color {
        switch kind {
        case .started, .finished: return .green
        case .model: return .blue
        case .tool: return .accentColor
        case .approval: return .orange
        case .question: return .purple
        case .answer: return .green
        case .plan: return .purple
        case .context: return .teal
        case .hook: return .pink
        case .diagnostic: return .cyan
        case .cost: return .green
        case .error: return .red
        }
    }

    private func copyJSON(_ run: RunRecord) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(run),
              let text = String(data: data, encoding: .utf8)
        else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
