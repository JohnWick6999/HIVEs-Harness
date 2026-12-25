import SwiftUI
import HiveHarnessCore

/// 项目规则:查看工作区 HIVE.md / AGENTS.md / CLAUDE.md / .hive/rules 的加载结果。
struct ProjectRulesSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var snapshot: ProjectRulesSnapshot = .empty
    @State private var selectedPath: String?

    private var selectedDocument: ProjectRuleDocument? {
        snapshot.documents.first { $0.path == selectedPath } ?? snapshot.documents.last
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("项目规则", "Project rules"))
                            .font(.title2.weight(.bold))
                        Text(L10n.t("自动把工作区约定注入 Agent 上下文;只读,不会执行。", "Automatically inject workspace conventions into the Agent context; read-only, never executed."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        reload()
                    } label: {
                        Label(L10n.t("重新扫描", "Rescan"), systemImage: "arrow.clockwise")
                    }
                }

                Toggle(isOn: Binding(
                    get: { state.config.agent.projectRulesEnabled },
                    set: { enabled in
                        state.config.agent.projectRulesEnabled = enabled
                        state.saveConfig()
                        reload()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("启用项目规则", "Enable project rules"))
                            .font(.callout.weight(.medium))
                        Text(L10n.t("关闭后规则不进入请求与 Context Bill;重新开启后下次请求生效。", "When off, rules are excluded from requests and the Context Bill; re-enabling takes effect on the next request."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Text(L10n.t("""
                加载顺序(优先级从低到高):工作区根 → 子目录;同目录 .hive/rules/*.md > HIVE.md > AGENTS.md > CLAUDE.md。
                子目录越深越优先。跳过 .git/.build/node_modules 等目录;指向工作区外的 symlink 会被忽略。
                """, "\n                Load order (low → high priority): workspace root → subdirectories; within one directory .hive/rules/*.md > HIVE.md > AGENTS.md > CLAUDE.md.\n                Deeper subdirectories take precedence. Directories such as .git/.build/node_modules are skipped, and symlinks pointing outside the workspace are ignored.\n                "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if snapshot.documents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.t("当前工作区还没有项目规则", "No project rules in this workspace yet"))
                            .font(.headline)
                        Text(L10n.t("在你的项目根目录创建以下任一文件即可自动加载:", "Create any of the following files in your project root to load them automatically:"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        rulePathHint("HIVE.md", L10n.t("HIVE 专用规则(优先级最高)", "HIVE-specific rules (highest priority)"))
                        rulePathHint("AGENTS.md", L10n.t("通用 Agent 约定(兼容 Codex 等)", "General Agent conventions (compatible with Codex, etc.)"))
                        rulePathHint("CLAUDE.md", L10n.t("兼容 Claude Code 的项目说明", "Project instructions compatible with Claude Code"))
                        rulePathHint(".hive/rules/*.md", L10n.t("按文件名排序的多条规则", "Multiple rules sorted by filename"))
                        Text(L10n.t("也可在工作区子目录放置同名文件实现就近覆盖。", "You can also place same-named files in workspace subdirectories for closer overrides."))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(HiveTheme.amberDeep)
                        Text(L10n.t("已加载 \(snapshot.documents.count) 条规则", "Loaded \(snapshot.documents.count) rules"))
                            .font(.caption.weight(.semibold))
                        if snapshot.truncatedDocuments > 0 {
                            Text(L10n.t("· \(snapshot.truncatedDocuments) 条单文件截断", "· \(snapshot.truncatedDocuments) truncated by single-file limit"))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        if snapshot.omittedCount > 0 {
                            Text(L10n.t("· \(snapshot.omittedCount) 条超出预算未加载", "· \(snapshot.omittedCount) omitted over budget"))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                    }

                    HStack(alignment: .top, spacing: 10) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(snapshot.documents) { document in
                                    let isSelected = document.path == selectedDocument?.path
                                    Button {
                                        selectedPath = document.path
                                    } label: {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(document.path)
                                                .font(.caption.weight(isSelected ? .semibold : .regular))
                                                .lineLimit(1)
                                            Text(L10n.t("范围 \(document.scope) · \(document.kind) · \(document.estimatedTokens) tok", "Scope \(document.scope) · \(document.kind) · \(document.estimatedTokens) tok"))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(6)
                                        .background(
                                            isSelected ? HiveTheme.amber.opacity(0.12) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(width: 235)

                        VStack(alignment: .leading, spacing: 6) {
                            if let document = selectedDocument {
                                HStack {
                                    Text(document.path)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(document.estimatedTokens) tokens")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                HStack(spacing: 8) {
                                    Text(L10n.t("范围 \(document.scope)", "Scope \(document.scope)"))
                                    Text(L10n.t("深度 \(document.depth)", "Depth \(document.depth)"))
                                    Text(L10n.t("优先级 \(document.priorityRank)", "Priority \(document.priorityRank)"))
                                    if document.truncated { Text(L10n.t("已截断", "Truncated")).foregroundStyle(.orange) }
                                }
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                ScrollView {
                                    Text(document.content)
                                        .font(.system(.caption, design: .monospaced))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(8)
                                }
                                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                                .frame(minHeight: 240)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 360)
                }
            }
            .padding(4)
        }
        .onAppear { reload() }
    }

    private func reload() {
        snapshot = ProjectRulesLoader.load(workspace: state.workspace)
        if let selectedPath, snapshot.documents.contains(where: { $0.path == selectedPath }) {
            self.selectedPath = selectedPath
        } else {
            selectedPath = snapshot.documents.last?.path
        }
    }

    private func rulePathHint(_ path: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(HiveTheme.amberDeep)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
