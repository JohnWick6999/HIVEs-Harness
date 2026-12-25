import SwiftUI
import HiveHarnessCore

/// N10a: 成本预算 / 价格估算 / 账本报表。
struct CostSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var budgetText: String = ""
    @State private var fallbackText: String = ""
    @State private var savedNote: String?

    private var report: CostReport { state.costReport }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("成本 Governor")
                            .font(.title2.weight(.bold))
                        Text("本地价格表估算 + JSONL 账本 + 周期预算门禁;默认不启用预算保护。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        state.refreshCostReport()
                    } label: {
                        Label("刷新报表", systemImage: "arrow.clockwise")
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { state.config.cost.enabled },
                        set: { newValue in
                            state.config.cost.enabled = newValue
                            state.saveConfig()
                            state.refreshCostReport()
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用成本记账与预算保护")
                                .font(.callout.weight(.medium))
                            Text("启用后:每次模型运行写入成本账本;周期花费达到预算时,新运行会被阻止,运行中则在下一次模型调用前暂停或按「超限动作」自动切换降级模型。关闭时不记账、不限制。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    HStack(spacing: 10) {
                        Text("预算 (USD)")
                            .font(.callout)
                        TextField("例如 5.00(0=不设上限)", text: $budgetText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 190)
                        Button("保存预算") {
                            let normalized = budgetText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let value = Double(normalized), value >= 0, value.isFinite else {
                                savedNote = "请输入 ≥0 的数字(如 5.00)"
                                return
                            }
                            state.config.cost.budgetUSD = value
                            state.saveConfig()
                            state.refreshCostReport()
                            savedNote = value == 0 ? "已保存:未设上限" : String(format: "已保存:预算 $%.2f", value)
                        }
                        Picker("周期", selection: Binding(
                            get: { state.config.cost.period },
                            set: { newValue in
                                state.config.cost.period = newValue
                                state.saveConfig()
                                state.refreshCostReport()
                            }
                        )) {
                            Text("每日").tag("daily")
                            Text("每月").tag("monthly")
                            Text("累计").tag("total")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Text("超限动作")
                            .font(.callout)
                        Picker("超限动作", selection: Binding(
                            get: { state.config.cost.onBudgetExceeded },
                            set: { newValue in
                                state.config.cost.onBudgetExceeded = newValue
                                state.saveConfig()
                            }
                        )) {
                            Text("暂停").tag("pause")
                            Text("切换降级模型").tag("switch")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                        Text("降级模型 id")
                            .font(.callout)
                        TextField("例如 local-fast / m2", text: $fallbackText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 170)
                            .disabled(state.config.cost.onBudgetExceeded != "switch")
                        Button("保存超限策略") {
                            state.config.cost.onBudgetExceeded = state.config.cost.onBudgetExceeded.lowercased() == "switch" ? "switch" : "pause"
                            let trimmed = fallbackText.trimmingCharacters(in: .whitespacesAndNewlines)
                            state.config.cost.fallbackModelID = trimmed.isEmpty ? nil : trimmed
                            state.saveConfig()
                            savedNote = state.config.cost.onBudgetExceeded == "switch"
                                ? "已保存:超限切换降级模型 \(trimmed.isEmpty ? "(未设置)" : trimmed)"
                                : "已保存:超限暂停"
                        }
                        Spacer()
                    }
                    Text("预算按所选周期从账本记录累计;0=不设上限(仍记账)。「暂停」:达到预算后在下一次模型调用前暂停并提示;「切换降级模型」:若 fallback 模型在默认 Agent 组或配置中可用,自动切换到它继续完成当前任务(本轮已请求的工具仍会执行);若找不到可用 fallback,回退为暂停。降级模型继续执行时原预算已超,仍会累计实际成本并写入账本;下一次新运行会被预检阻止。已发生的模型调用费用无法撤销。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let savedNote {
                        Text(savedNote).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hiveCard(padding: 0, corner: 10)

                // 当前周期摘要
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(report.periodLabel)成本")
                            .font(.headline)
                        Spacer()
                        if report.isOverBudget {
                            Text("已超预算")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                        } else if report.budgetEnabled, report.budgetUSD > 0 {
                            Text(String(format: "剩余 $%.4f", report.remainingUSD ?? 0))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(report.summary)
                        .font(.callout)
                        .textSelection(.enabled)
                    if report.budgetEnabled, report.budgetUSD > 0 {
                        ProgressView(value: report.budgetRatio)
                            .tint(report.isOverBudget ? .red : (report.budgetRatio >= 0.8 ? .orange : .accentColor))
                    }
                    HStack(spacing: 14) {
                        Text("运行 \(report.runCount)")
                        Text("已定价 \(report.pricedRunCount)")
                        if report.unpricedRunCount > 0 {
                            Text("未定价 \(report.unpricedRunCount)").foregroundStyle(.orange)
                        }
                        Text("tokens \(report.promptTokens + report.completionTokens)(缓存 \(report.cachedTokens))")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    if report.unpricedRunCount > 0 {
                        Text("部分模型不在内置示例价格表中,成本按 $0 计;可在 config.json 的 cost.prices 里用模型 id 子串补充价格(每百万 token USD)。")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hiveCard(padding: 0, corner: 10)

                if !report.byModel.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("按模型").font(.headline)
                        ForEach(report.byModel) { item in
                            HStack(spacing: 8) {
                                Text(item.model).font(.caption.weight(.medium))
                                Spacer()
                                Text("\(item.runs) 次 · \(item.promptTokens + item.completionTokens) tok").font(.caption2).foregroundStyle(.secondary)
                                Text(String(format: "$%.4f", item.costUSD)).font(.caption.monospacedDigit())
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                }

                if !report.recent.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("最近记录").font(.headline)
                        ForEach(report.recent) { record in
                            HStack(spacing: 8) {
                                Text(record.model).font(.caption2.weight(.medium)).lineLimit(1)
                                Text(record.recordedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                if !record.priced { Text("未定价").font(.caption2).foregroundStyle(.orange) }
                                Text(String(format: "$%.5f", record.costUSD)).font(.caption2.monospacedDigit())
                            }
                        }
                        Text("账本:~/Library/Application Support/HiveHarness/costs/ledger.jsonl")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                }

                Text("""
                说明:
                • 价格表为内置示例估算(每百万 token USD),可能随官方调价过期;请按实际账单在 config.json 的 "cost": {"prices": {"你的模型id子串": {"input_per_million": 0.27, "output_per_million": 1.10, "cached_input_per_million": 0.07}}} 覆盖。
                • 成本按 prompt/completion/cached token 估算;缓存命中价缺省沿用输入价;未知模型按 $0 并在报表标记未定价。
                • 预算门禁在 AgentLoop 内执行:App 主对话、CLI/headless、网关、Automations 都复用。前置用尽则拒绝新运行;运行中达到预算时暂停且不执行本轮待执行的工具。
                • 本地回退 / ollama 模型价格为 0。
                """)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(4)
        }
        .onAppear {
            budgetText = String(format: "%.2f", state.config.cost.budgetUSD)
            fallbackText = state.config.cost.fallbackModelID ?? ""
            state.refreshCostReport()
        }
    }
}
