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
                        Text("项目规则")
                            .font(.title2.weight(.bold))
                        Text("自动把工作区约定注入 Agent 上下文;只读,不会执行。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        reload()
                    } label: {
                        Label("重新扫描", systemImage: "arrow.clockwise")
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
                        Text("启用项目规则")
                            .font(.callout.weight(.medium))
                        Text("关闭后规则不进入请求与 Context Bill;重新开启后下次请求生效。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Text("""
                加载顺序(优先级从低到高):工作区根 → 子目录;同目录 .hive/rules/*.md > HIVE.md > AGENTS.md > CLAUDE.md。
                子目录越深越优先。跳过 .git/.build/node_modules 等目录;指向工作区外的 symlink 会被忽略。
                """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if snapshot.documents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("当前工作区还没有项目规则")
                            .font(.headline)
                        Text("在你的项目根目录创建以下任一文件即可自动加载:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        rulePathHint("HIVE.md", "HIVE 专用规则(优先级最高)")
                        rulePathHint("AGENTS.md", "通用 Agent 约定(兼容 Codex 等)")
                        rulePathHint("CLAUDE.md", "兼容 Claude Code 的项目说明")
                        rulePathHint(".hive/rules/*.md", "按文件名排序的多条规则")
                        Text("也可在工作区子目录放置同名文件实现就近覆盖。")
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
                        Text("已加载 \(snapshot.documents.count) 条规则")
                            .font(.caption.weight(.semibold))
                        if snapshot.truncatedDocuments > 0 {
                            Text("· \(snapshot.truncatedDocuments) 条单文件截断")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        if snapshot.omittedCount > 0 {
                            Text("· \(snapshot.omittedCount) 条超出预算未加载")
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
                                            Text("范围 \(document.scope) · \(document.kind) · \(document.estimatedTokens) tok")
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
                                    Text("范围 \(document.scope)")
                                    Text("深度 \(document.depth)")
                                    Text("优先级 \(document.priorityRank)")
                                    if document.truncated { Text("已截断").foregroundStyle(.orange) }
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
