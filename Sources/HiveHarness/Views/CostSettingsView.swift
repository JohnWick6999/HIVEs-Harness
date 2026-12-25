import SwiftUI
import HiveHarnessCore

/// N10a: 成本预算 / 价格估算 / 账本报表。
struct CostSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var budgetText: String = ""
    @State private var fallbackText: String = ""
    @State private var savedNote: String?

    private var report: CostReport { state.costReport }

    private func localizedPeriodLabel(_ raw: String) -> String {
        switch raw {
        case "今日": return L10n.t("今日", "Today")
        case "本月": return L10n.t("本月", "This month")
        case "累计": return L10n.t("累计", "Total")
        default: return raw
        }
    }

    private var localizedSummary: String {
        let period = localizedPeriodLabel(report.periodLabel)
        let budgetPart: String
        if report.budgetEnabled, report.budgetUSD > 0 {
            budgetPart = String(
                format: L10n.t(" / 预算 $%.2f · 剩余 $%.2f", " / budget $%.2f · $%.2f remaining"),
                report.budgetUSD, report.remainingUSD ?? 0
            )
        } else {
            budgetPart = report.budgetEnabled
                ? L10n.t(" · 未设上限", " · no limit")
                : L10n.t(" · 预算保护未启用", " · budget protection off")
        }
        return String(
            format: L10n.t("%@ $%.4f%@ · %d 次运行 · %d tokens", "%@ $%.4f%@ · %d runs · %d tokens"),
            period, report.spentUSD, budgetPart, report.runCount, report.promptTokens + report.completionTokens
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.t("成本 Governor", "Cost governor")).font(.headline)
                            HelpHintButton(anchor: "cost")
                        }
                            .font(.title2.weight(.bold))
                        Text(L10n.t("本地价格表估算 + JSONL 账本 + 周期预算门禁;默认不启用预算保护。", "Local price-table estimates + JSONL ledger + periodic budget gate; budget protection is off by default."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        state.refreshCostReport()
                    } label: {
                        Label(L10n.t("刷新报表", "Refresh report"), systemImage: "arrow.clockwise")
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
                            Text(L10n.t("启用成本记账与预算保护", "Enable cost tracking and budget protection"))
                                .font(.callout.weight(.medium))
                            Text(L10n.t("启用后:每次模型运行写入成本账本;周期花费达到预算时,新运行会被阻止,运行中则在下一次模型调用前暂停或按「超限动作」自动切换降级模型。关闭时不记账、不限制。", "When enabled, every model run is written to the cost ledger. Once spending in the period reaches the budget, new runs are blocked and an in-flight run pauses before its next model call or switches to a fallback model according to \"On budget overrun\". When off, nothing is recorded or limited."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    HStack(spacing: 10) {
                        Text(L10n.t("预算 (USD)", "Budget (USD)"))
                            .font(.callout)
                        TextField(L10n.t("例如 5.00(0=不设上限)", "e.g. 5.00 (0 = no limit)"), text: $budgetText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 190)
                        Button(L10n.t("保存预算", "Save budget")) {
                            let normalized = budgetText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let value = Double(normalized), value >= 0, value.isFinite else {
                                savedNote = L10n.t("请输入 ≥0 的数字(如 5.00)", "Enter a number ≥ 0 (e.g. 5.00)")
                                return
                            }
                            state.config.cost.budgetUSD = value
                            state.saveConfig()
                            state.refreshCostReport()
                            savedNote = value == 0 ? L10n.t("已保存:未设上限", "Saved: no limit") : String(format: L10n.t("已保存:预算 $%.2f", "Saved: budget $%.2f"), value)
                        }
                        Picker(L10n.t("周期", "Period"), selection: Binding(
                            get: { state.config.cost.period },
                            set: { newValue in
                                state.config.cost.period = newValue
                                state.saveConfig()
                                state.refreshCostReport()
                            }
                        )) {
                            Text(L10n.t("每日", "Daily")).tag("daily")
                            Text(L10n.t("每月", "Monthly")).tag("monthly")
                            Text(L10n.t("累计", "Cumulative")).tag("total")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Text(L10n.t("超限动作", "On budget overrun"))
                            .font(.callout)
                        Picker(L10n.t("超限动作", "On budget overrun"), selection: Binding(
                            get: { state.config.cost.onBudgetExceeded },
                            set: { newValue in
                                state.config.cost.onBudgetExceeded = newValue
                                state.saveConfig()
                            }
                        )) {
                            Text(L10n.t("暂停", "Pause")).tag("pause")
                            Text(L10n.t("切换降级模型", "Switch to fallback model")).tag("switch")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                        Text(L10n.t("降级模型 id", "Fallback model ID"))
                            .font(.callout)
                        TextField(L10n.t("例如 local-fast / m2", "e.g. local-fast / m2"), text: $fallbackText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 170)
                            .disabled(state.config.cost.onBudgetExceeded != "switch")
                        Button(L10n.t("保存超限策略", "Save overrun policy")) {
                            state.config.cost.onBudgetExceeded = state.config.cost.onBudgetExceeded.lowercased() == "switch" ? "switch" : "pause"
                            let trimmed = fallbackText.trimmingCharacters(in: .whitespacesAndNewlines)
                            state.config.cost.fallbackModelID = trimmed.isEmpty ? nil : trimmed
                            state.saveConfig()
                            savedNote = state.config.cost.onBudgetExceeded == "switch"
                                ? L10n.t("已保存:超限切换降级模型 \(trimmed.isEmpty ? "(未设置)" : trimmed)", "Saved: switched to fallback model on overrun \(trimmed.isEmpty ? "(not set)" : trimmed)")
                                : L10n.t("已保存:超限暂停", "Saved: pause on overrun")
                        }
                        Spacer()
                    }
                    Text(L10n.t("预算按所选周期从账本记录累计;0=不设上限(仍记账)。「暂停」:达到预算后在下一次模型调用前暂停并提示;「切换降级模型」:若 fallback 模型在默认 Agent 组或配置中可用,自动切换到它继续完成当前任务(本轮已请求的工具仍会执行);若找不到可用 fallback,回退为暂停。降级模型继续执行时原预算已超,仍会累计实际成本并写入账本;下一次新运行会被预检阻止。已发生的模型调用费用无法撤销。", "The budget accumulates from ledger records for the selected period; 0 = no limit (still recorded). \"Pause\": once the budget is reached, pause before the next model call and show a notice. \"Switch to fallback model\": if the fallback model is available in the default Agent group or config, switch to it automatically to finish the current task (tools already requested in this turn still run); if no usable fallback is found, fall back to pausing. While the fallback continues running, the original budget is already exceeded, so actual cost keeps accumulating in the ledger; the next new run is blocked by the pre-check. Charges for model calls already made cannot be undone."))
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
                        Text(L10n.t("\(report.periodLabel)成本", "\(localizedPeriodLabel(report.periodLabel)) cost"))
                            .font(.headline)
                        Spacer()
                        if report.isOverBudget {
                            Text(L10n.t("已超预算", "Over budget"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                        } else if report.budgetEnabled, report.budgetUSD > 0 {
                            Text(String(format: L10n.t("剩余 $%.4f", "Remaining $%.4f"), report.remainingUSD ?? 0))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(localizedSummary)
                        .font(.callout)
                        .textSelection(.enabled)
                    if report.budgetEnabled, report.budgetUSD > 0 {
                        ProgressView(value: report.budgetRatio)
                            .tint(report.isOverBudget ? .red : (report.budgetRatio >= 0.8 ? .orange : .accentColor))
                    }
                    HStack(spacing: 14) {
                        Text(L10n.t("运行 \(report.runCount)", "Runs \(report.runCount)"))
                        Text(L10n.t("已定价 \(report.pricedRunCount)", "Priced \(report.pricedRunCount)"))
                        if report.unpricedRunCount > 0 {
                            Text(L10n.t("未定价 \(report.unpricedRunCount)", "Unpriced \(report.unpricedRunCount)")).foregroundStyle(.orange)
                        }
                        Text(L10n.t("tokens \(report.promptTokens + report.completionTokens)(缓存 \(report.cachedTokens))", "tokens \(report.promptTokens + report.completionTokens) (cached \(report.cachedTokens))"))
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    if report.unpricedRunCount > 0 {
                        Text(L10n.t("部分模型不在内置示例价格表中,成本按 $0 计;可在 config.json 的 cost.prices 里用模型 id 子串补充价格(每百万 token USD)。", "Some models are not in the built-in sample price table and are costed at $0. Add prices by model-ID substring under cost.prices in config.json (USD per million tokens)."))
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
                        Text(L10n.t("按模型", "By model")).font(.headline)
                        ForEach(report.byModel) { item in
                            HStack(spacing: 8) {
                                Text(item.model).font(.caption.weight(.medium))
                                Spacer()
                                Text(L10n.t("\(item.runs) 次 · \(item.promptTokens + item.completionTokens) tok", "\(item.runs) runs · \(item.promptTokens + item.completionTokens) tok")).font(.caption2).foregroundStyle(.secondary)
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
                        Text(L10n.t("最近记录", "Recent records")).font(.headline)
                        ForEach(report.recent) { record in
                            HStack(spacing: 8) {
                                Text(record.model).font(.caption2.weight(.medium)).lineLimit(1)
                                Text(record.recordedAt.hiveFormatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                if !record.priced { Text(L10n.t("未定价", "Unpriced")).font(.caption2).foregroundStyle(.orange) }
                                Text(String(format: "$%.5f", record.costUSD)).font(.caption2.monospacedDigit())
                            }
                        }
                        Text(L10n.t("账本:~/Library/Application Support/HiveHarness/costs/ledger.jsonl", "Ledger: ~/Library/Application Support/HiveHarness/costs/ledger.jsonl"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                }

                Text(L10n.t("""
                说明:
                • 价格表为内置示例估算(每百万 token USD),可能随官方调价过期;请按实际账单在 config.json 的 "cost": {"prices": {"你的模型id子串": {"input_per_million": 0.27, "output_per_million": 1.10, "cached_input_per_million": 0.07}}} 覆盖。
                • 成本按 prompt/completion/cached token 估算;缓存命中价缺省沿用输入价;未知模型按 $0 并在报表标记未定价。
                • 预算门禁在 AgentLoop 内执行:App 主对话、CLI/headless、网关、Automations 都复用。前置用尽则拒绝新运行;运行中达到预算时暂停且不执行本轮待执行的工具。
                • 本地回退 / ollama 模型价格为 0。
                """, "\n                Notes:\n                • The price table contains built-in sample estimates (USD per million tokens) and may become outdated when vendors change prices; override it with your actual bill in config.json under \"cost\": {\"prices\": {\"your-model-id-substring\": {\"input_per_million\": 0.27, \"output_per_million\": 1.10, \"cached_input_per_million\": 0.07}}}.\n                • Cost is estimated from prompt/completion/cached tokens; cached input defaults to the input price; unknown models cost $0 and are flagged as unpriced in the report.\n                • The budget gate runs inside AgentLoop and is shared by the app chat, CLI/headless, gateway, and automations. When the budget is already exhausted, new runs are rejected; if the budget is reached mid-run, the run pauses and does not execute the tools pending for this turn.\n                • Local fallback / ollama models cost 0.\n                "))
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
