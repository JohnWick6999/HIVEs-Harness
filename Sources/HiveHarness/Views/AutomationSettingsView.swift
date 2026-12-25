import AppKit
import SwiftUI
import HiveHarnessCore

/// 本地 Automations(N6b):cron / 文件监听 / Git post-commit 触发只读 Agent 运行。
struct AutomationSettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地 Automations")
                            .font(.title2.weight(.bold))
                        Text("cron 定时 / 文件变更 / Git post-commit 触发只读 Agent 运行;本机执行,不依赖云。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        state.reloadAutomations()
                    } label: {
                        Label("重新扫描", systemImage: "arrow.clockwise")
                    }
                }

                Toggle(isOn: Binding(
                    get: { state.config.agent.automationsEnabled },
                    set: { enabled in
                        state.config.agent.automationsEnabled = enabled
                        state.saveConfig()
                        state.reloadAutomations()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用本地 Automations（N6b）")
                            .font(.callout.weight(.medium))
                        Text("默认关闭。还需工作区 `.hive/automations.json` 中 enabled=true;启用后每 15 秒在本地检查触发条件。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Text("""
                触发方式:
                • schedule — 5 段 cron(分 时 日 月 周,本地时区;app 关闭期间不补跑)
                • file — 监听工作区相对 glob(如 Sources/**/*.swift),首轮建立基线,变化才触发
                • gitHook — 监听 Git HEAD 变化(等价 post-commit;不修改仓库 .git/hooks)
                执行:只读工具白名单(read/list/glob/grep/PDF/memory search/skills),不能写文件、跑 shell 或改 Git;结果写入运行日志 + automations/audit.jsonl。
                """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if let error = state.automationError {
                    Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                }

                if state.automationConfiguration.automations.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("当前工作区还没有 Automations")
                            .font(.headline)
                        Text("创建工作区 `.hive/automations.json` 并设置 \"enabled\": true。示例:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("""
                        {
                          "version": 1,
                          "enabled": true,
                          "automations": [
                            {"id": "daily-check", "trigger": "schedule", "cron": "0 9 * * 1-5",
                             "prompt": "总结仓库当前状态与未提交变更,不要修改文件。"},
                            {"id": "source-watch", "trigger": "file", "path": "Sources/**/*.swift",
                             "prompt": "检查最近变更的 Swift 文件是否有明显风险。"}
                          ]
                        }
                        """)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                        Text("详细说明:docs/AUTOMATIONS.md")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                } else {
                    ForEach(state.automationConfiguration.automations) { automation in
                        automationRow(automation)
                    }
                }
            }
            .padding(4)
        }
        .onAppear { state.reloadAutomations() }
    }

    private func automationRow(_ automation: AutomationDefinition) -> some View {
        let last = state.automationRuntime.lastRuns[automation.id]
        let running = state.automationRunningID == automation.id
        let configured = state.config.agent.automationsEnabled && state.automationConfiguration.enabled
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Circle()
                    .fill(automation.enabled ? (configured ? .green : .orange) : .secondary)
                    .frame(width: 7, height: 7)
                Text(automation.name)
                    .font(.callout.weight(.semibold))
                Text(automation.triggerSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if running {
                    ProgressView().controlSize(.small)
                }
                Button("立即运行") {
                    Task { await state.runAutomationNow(automation) }
                }
                .controlSize(.small)
                .disabled(running || state.automationRunningID != nil)
            }
            Text(automation.prompt)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
            if let last {
                HStack(spacing: 8) {
                    Text(last.status == "completed" ? "上次成功" : "上次失败")
                        .foregroundStyle(last.status == "completed" ? .green : .red)
                    Text(last.startedAt.formatted(date: .abbreviated, time: .standard))
                    Text("\(last.durationMs)ms")
                    Text(last.trigger)
                    if let runID = last.runID { Text("run \(runID.prefix(8))") }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                Text(last.detail.isEmpty ? "(无输出)" : String(last.detail.prefix(220)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiveCard(padding: 0, corner: 10)
    }
}
