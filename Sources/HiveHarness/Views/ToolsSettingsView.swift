import SwiftUI
import HiveHarnessCore

/// 设置 → 工具：实用工具开关 + 可选在线增强（默认关闭）。详细说明在 HTML 帮助（问号可定位）。
struct ToolsSettingsView: View {
    @Environment(AppState.self) private var state
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage
    @State private var onlineKeyInput = ""
    @State private var keyLoaded = false
    @State private var notice: String?
    @State private var showKey = false

    private func tr(_ zh: String, _ en: String) -> String { L10n.t(zh, en, language: appLanguage) }

    private var catalog: [(name: String, icon: String, zh: String, en: String, zhDesc: String, enDesc: String)] {
        [
            ("calc", "plus.forwardslash.minus", L10n.t("计算器", "Calculator"), "Calculator", L10n.t("安全算术表达式（+ - * / % ^、括号、函数）；不执行代码。", "Safe arithmetic expressions (+ - * / % ^, parentheses, functions); does not execute code."), "Safe arithmetic expressions (+ - * / % ^, parentheses, functions); no code execution."),
            ("json_query", "curlybraces", L10n.t("JSON 查询", "JSON query"), "JSON query", L10n.t("解析内联 JSON 或工作区 JSON 文件；支持 a.b[0] 路径与美化输出。", "Parse inline JSON or a workspace JSON file; supports a.b[0] paths and pretty output."), "Parse inline JSON or a workspace JSON file; a.b[0] paths and pretty output."),
            ("datetime", "clock", L10n.t("日期时间", "Date & time"), "Date & time", L10n.t("当前时间，支持 IANA 时区与 iso/date/time/unix/human 格式。", "Current time with IANA time zones and iso/date/time/unix/human formats."), "Current time with IANA timezones and iso/date/time/unix/human formats."),
            ("hash_text", "number", L10n.t("哈希", "Hash"), "Hash", L10n.t("SHA-256 / SHA-1 / MD5，支持文本或工作区文件。", "SHA-256 / SHA-1 / MD5 for text or workspace files."), "SHA-256 / SHA-1 / MD5 for text or workspace files."),
            ("diff_text", "arrow.left.arrow.right", L10n.t("文本差异", "Text diff"), "Text diff", L10n.t("两段文本或两个文件的 unified 行级 diff。", "Unified line-level diff of two texts or two files."), "Unified line diff for two texts or two files."),
            ("regex", "text.magnifyingglass", L10n.t("正则", "Regex"), "Regex", L10n.t("匹配（含捕获组）或替换；无效正则明确报错。", "Match (with capture groups) or replace; invalid regexes report a clear error."), "Match (with groups) or replace; invalid patterns return clear errors."),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(tr("工具", "Tools")).font(.title2.weight(.bold))
                    HelpHintButton(anchor: "tools", hint: tr("打开工具帮助", "Open tools help"))
                    Spacer()
                }
                Text(tr("本地工具默认开启、可按项关闭；在线非本地方案默认关闭，由你显式选择并填写自己的 Key。详细说明见 HTML 帮助。",
                        "Local tools are on by default and can be disabled per item. Online non-local tools are off by default — opt in and use your own key. See the HTML help for details."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let notice { Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Binding(
                        get: { state.config.tools.utilityToolsEnabled },
                        set: { newValue in state.config.tools.utilityToolsEnabled = newValue; state.saveConfig() }
                    )) {
                        Text(tr("启用扩展实用工具", "Enable utility tools")).font(.callout.weight(.semibold))
                    }
                    .toggleStyle(.switch)
                    Text(tr("只影响下面的本地工具；核心读写/搜索/记忆/计划工具仍由工作模式控制。", "Only affects the local utilities below; core tools remain governed by work mode."))
                        .font(.caption2).foregroundStyle(.secondary)
                    ForEach(Array(catalog.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Rectangle().fill(HiveTheme.hairline).frame(height: 1) }
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: item.icon).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HiveTheme.amberDeep).frame(width: 22, height: 22)
                                .background(HiveTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(tr(item.zh, item.en)) · \(item.name)").font(.callout.weight(.medium))
                                Text(tr(item.zhDesc, item.enDesc)).font(.caption2).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            Toggle("", isOn: Binding(
                                get: { state.config.tools.isUtilityEnabled(item.name) },
                                set: { on in
                                    var disabled = Set(state.config.tools.disabledTools)
                                    if on { disabled.remove(item.name) } else { disabled.insert(item.name) }
                                    state.config.tools.disabledTools = Array(disabled).sorted()
                                    state.saveConfig()
                                }
                            ))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(!state.config.tools.utilityToolsEnabled)
                            .accessibilityLabel("\(item.name) \(tr("开关", "toggle"))")
                        }
                        .padding(.vertical, 5)
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)

                onlineCard
            }
            .padding(.bottom, 16)
        }
        .onAppear {
            if !keyLoaded {
                onlineKeyInput = state.onlineToolsKey(provider: state.config.tools.normalizedProvider)
                keyLoaded = true
            }
        }
        .onChange(of: state.config.tools.normalizedProvider) { _, newProvider in
            onlineKeyInput = state.onlineToolsKey(provider: newProvider)
            notice = tr("已切换到 \(newProvider == "tavily" ? "Tavily" : "Jina Reader")；Key 按 provider 分开保存。",
                        "Switched to \(newProvider == "tavily" ? "Tavily" : "Jina Reader"); keys are stored per provider.")
        }
    }

    private var onlineCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Toggle(isOn: Binding(
                    get: { state.config.tools.onlineEnabled },
                    set: { newValue in state.config.tools.onlineEnabled = newValue; state.saveConfig() }
                )) {
                    Text(tr("在线增强工具（非本地，默认关闭）", "Online tools (non-local, off by default)"))
                        .font(.callout.weight(.semibold))
                }
                .toggleStyle(.switch)
                HelpHintButton(anchor: "online-tools", hint: tr("打开在线工具帮助", "Open online tools help"))
            }
            Text(tr("启用后，查询/目标 URL 与必要上下文会发给你选择的第三方 provider；数据会离机，请确认其隐私条款。",
                    "When enabled, queries/target URLs and necessary context are sent to the third-party provider you choose. Data leaves this Mac; review its privacy terms."))
                .font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)

            Picker(tr("在线 provider", "Online provider"), selection: Binding(
                get: { state.config.tools.normalizedProvider },
                set: { newValue in state.config.tools.onlineProvider = newValue; state.saveConfig() }
            )) {
                Text(tr("Jina Reader（正文提取）", "Jina Reader (extract)")).tag("jina")
                Text("Tavily").tag("tavily")
            }
            .pickerStyle(.segmented).labelsHidden()
            .disabled(!state.config.tools.onlineEnabled)

            Text(state.config.tools.normalizedProvider == "jina"
                 ? tr("Jina Reader → `web_extract`（可免 Key；目标 URL 发给 r.jina.ai）",
                      "Jina Reader → `web_extract` (key optional; target URL sent to r.jina.ai)")
                 : tr("Tavily → `web_extract` + `online_search`（需 Key；查询/URL 发给 api.tavily.com）",
                      "Tavily → `web_extract` + `online_search` (key required; queries/URLs sent to api.tavily.com)"))
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Group {
                    if showKey { TextField(tr("API Key（仅 Keychain）", "API key (Keychain only)"), text: $onlineKeyInput) }
                    else { SecureField(tr("API Key（仅 Keychain）", "API key (Keychain only)"), text: $onlineKeyInput) }
                }
                .textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                Button(tr("显示", "Show")) { showKey.toggle() }.controlSize(.small)
                Button(tr("保存 Key", "Save key")) {
                    let provider = state.config.tools.normalizedProvider
                    state.setOnlineToolsKey(onlineKeyInput, provider: provider)
                    onlineKeyInput = state.onlineToolsKey(provider: provider)
                    notice = onlineKeyInput.isEmpty ? tr("已清除 Key。", "Key cleared.") : tr("已保存 \(provider == "tavily" ? "Tavily" : "Jina") Key 到 Keychain。", "Saved \(provider == "tavily" ? "Tavily" : "Jina") key to Keychain.")
                }
                .disabled(!keyLoaded)
                Button(tr("清除", "Clear"), role: .destructive) {
                    let provider = state.config.tools.normalizedProvider
                    onlineKeyInput = ""
                    state.setOnlineToolsKey("", provider: provider)
                    notice = tr("已清除 Key。", "Key cleared.")
                }
                .controlSize(.small).disabled(!keyLoaded)
            }
            Text(tr("Key 按 provider 分槽只存 Keychain（tools.tavily.api_key / tools.jina.api_key），不入 config/本地账号/日志；仅官方固定 HTTPS 端点；本地/私网 URL 拒绝；与 web_search 同为外部执行——仅完全控制模式可用 + 审批 + taint 重审。",
                    "Keys are stored per provider in Keychain only (tools.tavily.api_key / tools.jina.api_key), never in config/local account/logs. Official fixed HTTPS endpoints only; local/private URLs rejected. Like web_search, these are external tools: full-access mode only, approval + taint re-approval."))
                .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
    }
}
