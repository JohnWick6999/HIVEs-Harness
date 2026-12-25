import AppKit
import SwiftUI
import HiveHarnessCore

/// 工作台:文件浏览、Git 变更、Shell(仅完全控制模式 + 确认)。
struct WorkbenchView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var currentPath = "."
    @State private var entries: [WorkspaceEntry] = []
    @State private var selectedFile: WorkspaceEntry?
    @State private var preview = ""
    @State private var error: String?

    @State private var changes = L10n.t("点击“刷新”查看工作区 Git 变更。", "Click “Refresh” to view workspace Git changes.")
    @State private var changesLoading = false

    @State private var shellCommand = ""
    @State private var shellOutput = ""
    @State private var shellRunning = false
    @State private var pendingShell = ""
    @State private var confirmShell = false

    @State private var gitBranchName = ""
    @State private var gitCommitMessage = ""
    @State private var gitPRTitle = ""
    @State private var gitPRBody = ""
    @State private var gitOutput = ""
    @State private var gitBusy = false
    @State private var pendingGitConfirmation: GitConfirmation?

    private struct GitConfirmation: Identifiable {
        enum Action { case push, pr }
        let id = UUID()
        let title: String
        let confirmLabel: String
        let message: String
        let action: Action
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch tab {
            case 0: filesTab
            case 1: changesTab
            default: shellTab
            }
        }
        .frame(width: 920, height: 640)
        .onAppear {
            loadFiles()
        }
        .onChange(of: tab) { _, value in
            if value == 1 { loadChanges() }
        }
        .confirmationDialog(
            L10n.t("执行 Shell 命令?", "Run shell command?"),
            isPresented: $confirmShell,
            presenting: pendingShell
        ) { command in
            Button(L10n.t("执行", "Run"), role: .destructive) { runShell(command) }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: { command in
            Text(command)
        }
        .confirmationDialog(
            pendingGitConfirmation?.title ?? L10n.t("确认 Git 操作?", "Confirm Git operation?"),
            isPresented: Binding(
                get: { pendingGitConfirmation != nil },
                set: { if !$0 { pendingGitConfirmation = nil } }
            ),
            presenting: pendingGitConfirmation
        ) { confirmation in
            Button(confirmation.confirmLabel, role: .destructive) { confirmGit(confirmation) }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {}
        } message: { confirmation in
            Text(confirmation.message)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "wrench.and.screwdriver")
                Text(L10n.t("工作台", "Workbench")).font(.title3.weight(.semibold))
            }
            Picker("", selection: $tab) {
                Text(L10n.t("文件", "Files")).tag(0)
                Text(L10n.t("变更", "Changes")).tag(1)
                Text("Shell").tag(2)
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            Spacer()
            if tab == 0 {
                Text(currentPath == "." ? L10n.t("工作区根目录", "Workspace root") : currentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if tab == 1 {
                Button(L10n.t("刷新", "Refresh")) { loadChanges() }
            }
            Button(L10n.t("关闭", "Close")) { dismiss() }
        }
        .padding(12)
    }

    // MARK: - 文件

    private var filesTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(L10n.t("上一级", "Up one level")) {
                    currentPath = parentPath
                    loadFiles()
                }
                .disabled(currentPath == ".")
                Button(L10n.t("工作区根目录", "Workspace root")) {
                    currentPath = "."
                    loadFiles()
                }
                Spacer()
                Button(L10n.t("在 Finder 中显示", "Reveal in Finder")) {
                    openInFinder()
                }
                .disabled(selectedFile == nil)
                Button(L10n.t("刷新", "Refresh")) { loadFiles() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()

            if let error {
                Text(L10n.coreMessage(error))
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(8)
            }

            HSplitView {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            fileRow(entry)
                        }
                    }
                    .padding(6)
                }
                .frame(minWidth: 260, idealWidth: 300)

                ScrollView {
                    Text(preview)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(minWidth: 420)
            }
        }
    }

    private func fileRow(_ entry: WorkspaceEntry) -> some View {
        Button {
            if entry.isDirectory {
                currentPath = entry.path
                loadFiles()
            } else {
                selectedFile = entry
                loadPreview(entry)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: entry.isDirectory ? "folder" : "doc.text")
                    .foregroundStyle(entry.isDirectory ? .blue : .secondary)
                Text(entry.name)
                    .lineLimit(1)
                Spacer()
                if !entry.isDirectory {
                    Text(ByteCountFormatter.string(
                        fromByteCount: Int64(entry.size),
                        countStyle: .file
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                selectedFile?.id == entry.id ? Color.blue.opacity(0.15) : Color.clear,
                in: RoundedRectangle(cornerRadius: 4)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var parentPath: String {
        let parts = currentPath.split(separator: "/")
        return parts.count <= 1 ? "." : parts.dropLast().joined(separator: "/")
    }

    private func loadFiles() {
        do {
            entries = try state.workspaceService.list(path: currentPath)
            error = nil
            selectedFile = nil
            preview = ""
        } catch {
            self.error = L10n.coreMessage(error.localizedDescription)
        }
    }

    private func loadPreview(_ entry: WorkspaceEntry) {
        do {
            preview = try state.workspaceService.read(path: entry.path)
        } catch {
            preview = L10n.coreMessage(error.localizedDescription)
        }
    }

    private func openInFinder() {
        let target = selectedFile.map {
            state.workspace.appendingPathComponent($0.path)
        } ?? state.workspace
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    // MARK: - 变更

    private var changesTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("git status --short + git diff")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("初始化 Git", "Initialize Git")) {
                    let service = state.workspaceService
                    Task {
                        _ = await Task.detached { try? service.runShell("git init -q") }.value
                        loadChanges()
                    }
                }
                Button(L10n.t("刷新", "Refresh")) { loadChanges() }
            }
            .padding(10)
            Divider()
            if changesLoading {
                ProgressView().padding(30)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(changes)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                        Divider()
                        gitActionsPanel
                    }
                }
            }
        }
    }

    private var gitActionsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(.secondary)
                Text(L10n.t("Git 操作", "Git actions"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(L10n.t("push / PR 会先确认; PR 使用本机 gh 登录", "push / PR asks for confirmation first; PR uses the local gh login"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if gitBusy {
                    ProgressView().controlSize(.small)
                }
            }
            HStack(spacing: 6) {
                TextField(L10n.t("分支名(如 feature/foo)", "Branch name (e.g. feature/foo)"), text: $gitBranchName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Button(L10n.t("创建/切换分支", "Create / switch branch")) { performGitBranch() }
                    .disabled(gitBusy || gitBranchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 6) {
                TextField(L10n.t("提交信息", "Commit message"), text: $gitCommitMessage)
                    .textFieldStyle(.roundedBorder)
                Button(L10n.t("暂存全部并提交", "Stage all and commit")) { performGitCommit() }
                    .disabled(gitBusy || gitCommitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 6) {
                Button(L10n.t("推送当前分支", "Push current branch")) {
                    pendingGitConfirmation = GitConfirmation(
                        title: L10n.t("推送当前分支?", "Push current branch?"),
                        confirmLabel: L10n.t("推送", "Push"),
                        message: L10n.t("将执行 git push -u origin <当前分支>(非强制)。推送前请确认 diff 与测试结果。", "This will run git push -u origin <current branch> (non-force). Review the diff and test results before pushing."),
                        action: .push
                    )
                }
                .disabled(gitBusy)
                Spacer()
            }
            HStack(spacing: 6) {
                TextField(L10n.t("PR 标题", "PR title"), text: $gitPRTitle)
                    .textFieldStyle(.roundedBorder)
                TextField(L10n.t("PR 描述(可选)", "PR description (optional)"), text: $gitPRBody)
                    .textFieldStyle(.roundedBorder)
                Button(L10n.t("创建 PR", "Create PR")) {
                    let title = gitPRTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = gitPRBody
                    pendingGitConfirmation = GitConfirmation(
                        title: L10n.t("创建 Pull Request?", "Create pull request?"),
                        confirmLabel: L10n.t("创建 PR", "Create PR"),
                        message: L10n.t("将通过本机 gh 创建 PR:\n\(title)\n(不会自动 push;请确认分支已推送且有权限)", "A PR will be created with the local gh:\\n\(title)\\n(no automatic push; make sure the branch is pushed and you have permission)"),
                        action: .pr
                    )
                    _ = body
                }
                .disabled(gitBusy || gitPRTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !gitOutput.isEmpty {
                ScrollView {
                    Text(gitOutput)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
                .padding(6)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(10)
    }

    private func performGitBranch() {
        let name = gitBranchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        runGitOperation { service in
            let text = try service.createOrSwitchBranch(name)
            return text
        }
    }

    private func performGitCommit() {
        let message = gitCommitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        runGitOperation { service in
            let staged = try service.stage()
            let commit = try service.commit(message: message)
            return L10n.t("\(staged)\n已提交 \(commit.shortHash) · \(commit.branch ?? "(detached)")\n\(commit.message)", "\(staged)\nCommitted \(commit.shortHash) · \(commit.branch ?? "(detached)")\n\(commit.message)")
        }
    }

    private func confirmGit(_ confirmation: GitConfirmation) {
        pendingGitConfirmation = nil
        switch confirmation.action {
        case .push:
            runGitOperation { service in
                let result = try service.push()
                return L10n.t("已推送 \(result.branch) → \(result.remote)\n\(result.output)", "Pushed \(result.branch) → \(result.remote)\\n\(result.output)")
            }
        case .pr:
            let title = gitPRTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = gitPRBody
            runGitOperation { service in
                let head = try service.currentBranch() ?? ""
                let base = try service.defaultBaseBranch()
                let result = try service.createPullRequest(PullRequestDraft(title: title, body: body, base: base, head: head))
                return result.url.map { L10n.t("已创建 PR: \($0)", "Created PR: \($0)") } ?? result.output
            }
        }
    }

    private func runGitOperation(_ operation: @escaping @Sendable (GitWorkflowService) throws -> String) {
        gitBusy = true
        gitOutput = ""
        let service = GitWorkflowService(root: state.workspace)
        Task {
            do {
                let text = try await Task.detached { try operation(service) }.value
                gitOutput = text
            } catch {
                gitOutput = L10n.t("Git 操作失败: \(error.localizedDescription)", "Git operation failed: \(error.localizedDescription)")
            }
            gitBusy = false
            loadChanges()
        }
    }

    private func loadChanges() {
        changesLoading = true
        let service = state.workspaceService
        Task {
            let text = await Task.detached {
                let status = service.gitStatus()
                let diff = service.gitDiff()
                return [status, diff]
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .joined(separator: "\n\n")
            }.value
            changes = text.isEmpty ? L10n.t("（没有变更,或工作区不是 Git 仓库）", "(No changes, or the workspace is not a Git repository)") : text
            changesLoading = false
        }
    }

    // MARK: - Shell

    private var shellTab: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
                TextField(L10n.t("输入命令(在完全控制模式下会先确认)", "Enter a command (confirmed first in Full control mode)"), text: $shellCommand)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { requestShell() }
                Button(shellRunning ? L10n.t("运行中…", "Running…") : L10n.t("运行", "Run")) { requestShell() }
                    .disabled(shellRunning || shellCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.t("清空", "Clear")) { shellOutput = "" }
            }
            .padding(10)

            if state.config.agent.workMode != .full {
                Text(L10n.t("Shell 仅在完全控制模式下可用。请在顶栏切换到完全控制模式(需要系统身份验证)。", "Shell is only available in Full control mode. Switch to Full control in the top bar (requires system authentication)."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            Divider()
            ScrollView {
                Text(shellOutput.isEmpty ? L10n.t("输出会显示在这里。", "Output will appear here.") : shellOutput)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(shellOutput.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
    }

    private func requestShell() {
        let command = shellCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        guard state.config.agent.workMode == .full else {
            shellOutput = L10n.t("需要先切换到完全控制模式。", "Switch to Full control mode first.")
            return
        }
        pendingShell = command
        confirmShell = true
    }

    private func runShell(_ command: String) {
        shellRunning = true
        shellOutput = "$ \(command)\n"
        let service = state.workspaceService
        Task {
            let result = await Task.detached { try? service.runShell(command) }.value
            if let result {
                var text = "$ \(command)\nexit \(result.exitCode)"
                if result.timedOut { text += L10n.t(" (超时)", " (timed out)") }
                text += "\n"
                if !result.stdout.isEmpty { text += result.stdout }
                if !result.stderr.isEmpty { text += "\n[stderr]\n" + result.stderr }
                shellOutput = text
            } else {
                shellOutput += L10n.t("\n执行失败", "\\nExecution failed")
            }
            shellRunning = false
        }
    }
}
