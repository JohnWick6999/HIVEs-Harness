import SwiftUI
import HiveHarnessCore

/// 首次启动引导（双语；默认 English）：功能概览 → 可选本地账号 → 使用条款/隐私确认。
/// 文案保持简洁；详细内容通过 `?` / 链接跳转到 HTML 帮助文档。
struct OnboardingView: View {
    @Environment(AppState.self) private var state
    @State private var step = 0
    @State private var displayName = ""
    @State private var acceptedTerms = false
    @State private var useNewAccount = false

    private var lang: String { state.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, language: lang) }

    var body: some View {
        ZStack {
            HiveBackground()
            VStack(spacing: 0) {
                topBar
                Group {
                    switch step {
                    case 0: welcomeStep
                    case 1: accountStep
                    default: termsStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                footer
            }
        }
        .frame(width: 820, height: 650)
        .tint(HiveTheme.amberDeep)
        .environment(\.locale, Locale(identifier: lang == "zh" ? "zh_CN" : "en_US"))
        .interactiveDismissDisabled(true)
        .onAppear {
            if displayName.isEmpty { displayName = state.localAccount?.displayName ?? "" }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 10) {
            HiveMark(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("HIVE's Harness").font(.system(.callout, design: .rounded).weight(.bold))
                Text(t("首个公开测试版 · Beta 0.1.0", "First public beta · Beta 0.1.0"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            // Language is chosen here; default English. Persisted to UserDefaults + local account profile.
            Picker("Language", selection: Binding(
                get: { state.appLanguage },
                set: { state.setAppLanguage($0) }
            )) {
                Text("English").tag("en")
                Text("中文").tag("zh")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 132)
            .help(t("界面语言（默认 English）", "Interface language (default English)"))
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? HiveTheme.amberDeep : Color.secondary.opacity(0.25))
                        .frame(width: index == step ? 20 : 6, height: 5)
                }
            }
            Text("\(step + 1) / 3").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            if step < 2 {
                Button(t("跳过引导", "Skip intro")) {
                    withAnimation(.easeInOut(duration: 0.18)) { step = 2 }
                }
                .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 15)
        .overlay(alignment: .bottom) { Rectangle().fill(HiveTheme.hairline).frame(height: 1) }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button(t("上一步", "Back")) { withAnimation { step -= 1 } }
                    .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
            }
            Spacer()
            if step == 1 {
                Button(t("跳过本地账号，继续", "Skip local account")) { withAnimation { step = 2 } }
                    .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
            }
            Button { advance() } label: {
                HStack(spacing: 6) {
                    Text(primaryTitle).font(.callout.weight(.semibold))
                    Image(systemName: step == 2 ? "arrow.right.circle.fill" : "arrow.right").font(.caption)
                }
                .padding(.horizontal, 16).frame(height: 34)
                .background(HiveTheme.amberDeep, in: Capsule())
                .foregroundStyle(.white)
                .opacity(primaryDisabled ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(primaryDisabled)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 26).padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(HiveTheme.hairline).frame(height: 1) }
    }

    private var primaryTitle: String {
        switch step {
        case 0: return t("开始设置", "Get started")
        case 1:
            if state.localAccountProfile != nil, !useNewAccount { return t("恢复设置并继续", "Restore & continue") }
            return t("创建本地账号并继续", "Create local account")
        default: return t("同意并进入 HIVE's Harness", "Agree & enter HIVE's Harness")
        }
    }

    private var primaryDisabled: Bool {
        switch step {
        case 1:
            if state.localAccountProfile != nil, !useNewAccount { return false }
            return displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 2: return !acceptedTerms
        default: return false
        }
    }

    private func advance() {
        switch step {
        case 0: withAnimation { step = 1 }
        case 1:
            if state.localAccountProfile != nil, !useNewAccount {
                if state.restoreLocalAccountSettings() { withAnimation { step = 2 } }
            } else if state.registerLocalAccount(displayName: displayName) {
                withAnimation { step = 2 }
            }
        default:
            guard acceptedTerms else { return }
            state.completeOnboarding()
        }
    }

    // MARK: 1. Welcome

    private var welcomeStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    HiveMark(size: 52)
                    Text(t("欢迎使用 HIVE's Harness", "Welcome to HIVE's Harness"))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text(t("本地优先的 macOS 原生 AI Agent。把任务、工具、权限与成本都放在你手里。",
                           "A local-first, native macOS AI agent. Tasks, tools, permissions and cost stay in your hands."))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.top, 2)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    featureCard("bubble.left.and.text.bubble.right", t("对话与工具", "Chat & tools"),
                                t("多模型 / 本地 Ollama；读写、搜索、终端受控执行；审批与检查点。",
                                  "Cloud or local Ollama. Files, search, sandboxed commands; approvals & checkpoints."))
                    featureCard("checklist", t("任务看板", "Task board"),
                                t("Header「任务」入口显示进度；紧凑 popover 看板；Agent 自动维护计划。",
                                  "Header Task button shows progress; compact popover board; agent maintains the plan."))
                    featureCard("person.3.fill", t("worktree 团队", "Worktree team"),
                                t("每任务独立 worktree/分支；2–4 并发 Agent；审查与冲突处理。",
                                  "One worktree/branch per task; 2–4 parallel agents; review & conflict handling."))
                    featureCard("lock.shield.fill", t("本地与可审计", "Local & auditable"),
                                t("数据留在本机；Key 只进 Keychain；成本账本/日志/trace；高风险默认关闭。",
                                  "Data stays local; keys only in Keychain; cost ledger/logs/traces; risky tools off by default."))
                }

                HStack(spacing: 18) {
                    stepHint("1", t("了解功能", "Explore"), active: true)
                    stepHint("2", t("可选本地账号", "Local account"), active: false)
                    stepHint("3", t("条款与隐私确认", "Terms & privacy"), active: false)
                }

                Text(t("这是 Beta 测试版：请先备份数据，在独立工作区试用。详细说明见完整帮助文档。",
                       "This is a beta: back up your data and try it in a separate workspace. See the full help for details."))
                    .font(.caption2).foregroundStyle(.tertiary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 30).padding(.vertical, 16)
        }
    }

    private func featureCard(_ icon: String, _ title: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(HiveTheme.amberDeep).frame(width: 24, height: 24)
                .background(HiveTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(desc).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(11).frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .hiveCard(padding: 0, corner: 11)
    }

    private func stepHint(_ n: String, _ text: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text(n).font(.system(size: 10, weight: .bold, design: .rounded))
                .frame(width: 18, height: 18)
                .background(active ? HiveTheme.amberDeep : Color.secondary.opacity(0.18), in: Circle())
                .foregroundStyle(active ? .white : .secondary)
            Text(text).font(.caption2).foregroundStyle(active ? .primary : .secondary)
        }
    }

    // MARK: 2. Local account (optional)

    private var accountStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("推荐：创建一个本地账号", "Recommended: create a local account"))
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                        Text(t("可选、无密码/邮箱/手机号、不联网；只在本机保存显示名与非敏感设置快照，卸载重装后可快速恢复。",
                               "Optional. No password, email or phone; never uploaded. Saves a display name and non-sensitive settings snapshot on this Mac so you can restore after reinstalling."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    HelpHintButton(anchor: "local-account",
                                   hint: t("了解本地账号/恢复机制", "How local accounts & restore work"))
                }

                if let profile = state.localAccountProfile, !useNewAccount {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundStyle(HiveTheme.amberDeep)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("检测到本机已有本地账号：\(profile.account.displayName)",
                                       "Local account found on this Mac: \(profile.account.displayName)"))
                                    .font(.callout.weight(.semibold))
                                Text(t("设置快照保存于 \(profile.savedAt.hiveFormatted(date: .abbreviated, time: .shortened))",
                                       "Settings snapshot saved \(profile.savedAt.hiveFormatted(date: .abbreviated, time: .shortened))"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(t("可恢复", "Restorable")).font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(HiveTheme.amber.opacity(0.14), in: Capsule()).foregroundStyle(HiveTheme.amberDeep)
                        }
                        Text(state.localAccountStoragePath).font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary).textSelection(.enabled).lineLimit(2)
                        Text(t("恢复会把该快照中的模型/外观/成本策略等非敏感设置应用回来；API Key 不在快照中，仍由系统 Keychain 管理。",
                               "Restore applies non-sensitive settings (models, appearance, cost policy…). API keys are not in the snapshot; they stay in Keychain."))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(t("改用新账号（覆盖本机账号文件）", "Use a new account (overwrite local file)")) { useNewAccount = true }
                            .buttonStyle(.plain).font(.caption2).foregroundStyle(HiveTheme.amberDeep)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t("显示名（仅本机可见）", "Display name (local only)"))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        TextField(t("例如 Beta Tester", "e.g. Beta Tester"), text: $displayName)
                            .textFieldStyle(.roundedBorder).font(.callout).frame(maxWidth: 360)
                        if state.localAccountProfile != nil {
                            Text(t("已有一个本地账号；创建会覆盖本机账号文件，不删除工作区/Key。",
                                   "A local account already exists; creating one overwrites the local account file (workspace/keys are untouched)."))
                                .font(.caption2).foregroundStyle(.orange)
                            Button(t("返回使用已有账号", "Use existing account")) { useNewAccount = false }
                                .buttonStyle(.plain).font(.caption2).foregroundStyle(HiveTheme.amberDeep)
                        }
                        if let notice = state.localAccountNotice { Text(notice).font(.caption2).foregroundStyle(.secondary) }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
                }

                HStack(alignment: .top, spacing: 12) {
                    infoColumn(icon: "checkmark.circle.fill", color: .green, title: t("会保存", "Included"),
                               lines: [t("模型/提供商/回退链/Agent 偏好", "Models / providers / fallback chain / agent prefs"),
                                       t("外观（主题、玻璃、侧栏等）", "Appearance (theme, glass, sidebar…)"),
                                       t("成本策略/预算", "Cost policy / budget"),
                                       t("显示名与时间", "Display name & timestamps")])
                    infoColumn(icon: "xmark.circle.fill", color: .orange, title: t("不会保存", "Never included"),
                               lines: [t("API Key / Gateway Token（只在 Keychain）", "API keys / gateway token (Keychain only)"),
                                       t("聊天记录、记忆、工作区文件", "Chats, memories, workspace files"),
                                       t("成本账本、运行日志、产物", "Cost ledger, run logs, artifacts"),
                                       t("密码/邮箱/手机号（不收集）", "Password / email / phone (never collected)")])
                }

                Text(t("文件：\(state.localAccountStoragePath)。卸载通常保留 `~/Documents/HiveHarness/`，重装后引导会检测并允许恢复；可在 设置 → 本地账号 管理。",
                       "File: \(state.localAccountStoragePath). Reinstalling usually keeps `~/Documents/HiveHarness/`; the intro will detect it and offer restore. Manage later in Settings → Local account."))
                    .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            .padding(.horizontal, 30).padding(.vertical, 14)
        }
    }

    private func infoColumn(icon: String, color: Color, title: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) { Image(systemName: icon).foregroundStyle(color); Text(title).font(.caption.weight(.semibold)) }
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .top, spacing: 5) {
                    Text("•").foregroundStyle(.tertiary)
                    Text(line).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: 3. Terms

    private var termsStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("使用条款与隐私说明", "Terms of Use & Privacy"))
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                        Text(t("开始前请阅读并确认。Beta 测试版；本地账号可选；不同意条款将无法进入应用。",
                               "Please review and confirm. Beta software; the local account is optional; you cannot enter without accepting."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    HelpHintButton(anchor: "terms", hint: t("打开使用条款/隐私帮助", "Open terms & privacy help"))
                }

                VStack(alignment: .leading, spacing: 6) {
                    termRow("lock.shield.fill", t("本地优先与数据", "Local-first & data"),
                            t("会话、记忆、日志、设置默认保存在你的 Mac；除你主动调用模型/联网工具/MCP/网关外不上传。",
                              "Chats, memories, logs and settings stay on your Mac. Nothing is uploaded unless you invoke a model, online tool, MCP or gateway."))
                    termRow("arrow.up.right.circle.fill", t("模型与第三方服务", "Models & third parties"),
                            t("使用云端模型/在线工具时，提示词、上下文与必要结果会发送给你配置的服务商；本地 Ollama 不离开本机。",
                              "With cloud models or online tools, prompts, context and necessary results go to the provider you configure. Local Ollama stays on this Mac."))
                    termRow("key.fill", t("密钥安全", "Key safety"),
                            t("API Key 只存 macOS Keychain；不会写入 config、本地账号、聊天记录或日志。请勿把 Key 贴到模型名/Issue/截图。",
                              "API keys live only in macOS Keychain; never in config, local account, chats or logs. Never paste keys into model names, issues or screenshots."))
                    termRow("checkmark.shield.fill", t("权限与责任", "Permissions & responsibility"),
                            t("高风险能力默认关闭并受审批/沙箱约束；你对自己授权的操作与模型输出负责，请自行核验关键结果。",
                              "Risky capabilities are off by default and gated by approvals/sandbox. You are responsible for actions you authorize and should verify model output."))
                    termRow("exclamationmark.triangle.fill", t("Beta 软件", "Beta software"),
                            t("按「现状」提供，可能不稳定/丢数据/接口变化，不提供担保；请先备份并在独立工作区试用。GPL-3.0。",
                              "Provided as-is and as-available; may be unstable, lose data or change. No warranty. Back up first and try a separate workspace. GPL-3.0."))
                    termRow("person.fill", t("本地账号", "Local account"),
                            t("不是云账号，无密码/邮箱/手机号；仅在 `.hive/local-account/account.json` 保存显示名与非敏感设置快照。可跳过。",
                              "Not a cloud account; no password/email/phone. Only stores a display name and non-sensitive settings snapshot in `.hive/local-account/account.json`. Optional."))
                    termRow("hand.raised.fill", t("合规使用", "Acceptable use"),
                            t("不得违法或侵害他人权利；不得绕过审批/安全边界进行未授权访问。",
                              "Do not use it unlawfully or to harm others; do not bypass approvals or security boundaries."))
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)

                HStack(spacing: 16) {
                    Link(destination: URL(string: "https://github.com/JohnWick6999/HIVEs-Harness/blob/main/docs/TERMS.md")!) {
                        Label(t("完整《使用条款》", "Full Terms of Use"), systemImage: "doc.text")
                    }
                    Link(destination: URL(string: "https://github.com/JohnWick6999/HIVEs-Harness/blob/main/docs/PRIVACY.md")!) {
                        Label(t("完整《隐私说明》", "Full Privacy Notice"), systemImage: "hand.raised")
                    }
                    Spacer()
                    Button { HelpDocumentation.open(anchor: "terms", language: lang) } label: {
                        Label(t("HTML 帮助", "HTML help"), systemImage: "book")
                    }
                }
                .font(.caption).tint(HiveTheme.amberDeep)

                Button { acceptedTerms.toggle() } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: acceptedTerms ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(acceptedTerms ? HiveTheme.amberDeep : .secondary)
                        Text(t("我已阅读并同意《使用条款》与《隐私说明》，理解这是 Beta 测试版，并会在使用前备份数据。",
                               "I have read and agree to the Terms of Use and Privacy Notice, understand this is beta software, and will back up my data first."))
                            .font(.caption).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t("同意使用条款与隐私说明", "Agree to Terms and Privacy"))
                .padding(.top, 2)
            }
            .padding(.horizontal, 30).padding(.vertical, 14)
        }
    }

    private func termRow(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HiveTheme.amberDeep).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
