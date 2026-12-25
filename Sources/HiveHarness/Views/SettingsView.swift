import SwiftUI
import HiveHarnessCore

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var section: Section = .appearance
    /// 开发者选项默认折叠，点击标题展开；普通设置保持简洁。
    @AppStorage("settings.developerExpanded") private var developerExpanded = false
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage
    @AppStorage(HiveTheme.appearanceKey) private var appearance = HiveAppearance.system.rawValue
    @AppStorage(HiveTheme.glassIntensityKey) private var glassIntensity = HiveTheme.defaultGlassIntensity
    @AppStorage(HiveTheme.sidebarWidthKey) private var sidebarWidth = HiveTheme.defaultSidebarWidth
    @AppStorage(HiveTheme.showUsageBarKey) private var showUsageBar = true

    enum Section: String, CaseIterable, Identifiable {
        case appearance, artifacts, models, agent, tools, personas, account, rules, automations, cost, ledger, supplyChain, team, mcp, skills, gateway, memory, help, about

        var id: String { rawValue }

        /// 侧栏分组只影响展示顺序与归属；`allCases` 仍返回全部 19 个页面。
        static let common: [Section] = [
            .appearance, .models, .agent, .tools, .personas, .account, .cost,
            .team, .artifacts, .memory, .help, .about,
        ]

        /// 日常基本不用的高级能力，统一收进「开发者选项」。
        static let developer: [Section] = [
            .rules, .automations, .ledger, .supplyChain,
            .mcp, .skills, .gateway,
        ]

        var title: String {
            switch self {
            case .appearance: return L10n.t("外观", "Appearance")
            case .artifacts: return L10n.t("产物", "Artifacts")
            case .models: return L10n.t("模型", "Models")
            case .agent: return "Agent"
            case .tools: return L10n.t("工具", "Tools")
            case .personas: return L10n.t("人格", "Personas")
            case .account: return L10n.t("本地账号", "Local account")
            case .rules: return L10n.t("规则", "Rules")
            case .automations: return L10n.t("自动化", "Automations")
            case .cost: return L10n.t("成本", "Cost")
            case .ledger: return L10n.t("产物台账", "Artifact ledger")
            case .supplyChain: return L10n.t("供应链", "Supply chain")
            case .team: return L10n.t("团队", "Team")
            case .mcp: return "MCP"
            case .skills: return L10n.t("技能", "Skills")
            case .gateway: return L10n.t("网关", "Gateway")
            case .memory: return L10n.t("记忆", "Memory")
            case .help: return L10n.t("帮助", "Help")
            case .about: return L10n.t("关于", "About")
            }
        }

        var icon: String {
            switch self {
            case .appearance: return "paintpalette"
            case .artifacts: return "doc.richtext"
            case .models: return "cpu"
            case .agent: return "gearshape.2"
            case .tools: return "wrench.and.screwdriver"
            case .personas: return "person.2"
            case .account: return "person.crop.circle"
            case .rules: return "doc.text"
            case .automations: return "clock.arrow.2.circlepath"
            case .cost: return "dollarsign.circle"
            case .ledger: return "shippingbox"
            case .supplyChain: return "checkmark.shield"
            case .team: return "person.3"
            case .mcp: return "server.rack"
            case .skills: return "wand.and.stars"
            case .gateway: return "network"
            case .memory: return "brain"
            case .help: return "questionmark.circle"
            case .about: return "info.circle"
            }
        }
    }

    var body: some View {
        ZStack {
            HiveBackground()
            HStack(spacing: 0) {
                sidebar
                Rectangle()
                    .fill(HiveTheme.hairline)
                    .frame(width: 1)
                content
                    .id(appLanguage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(18)
            }
        }
        .frame(width: 940, height: 700)
        .tint(HiveTheme.amberDeep)
        .environment(\.locale, Locale(identifier: appLanguage == "zh" ? "zh_CN" : "en_US"))
        .preferredColorScheme(HiveAppearance(rawValue: appearance)?.colorScheme)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                HiveMark(size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("HIVE's Harness")
                        .font(.system(.callout, design: .rounded).weight(.bold))
                    Text(L10n.t("设置", "Settings"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)

            // 分组后条目变高；放在滚动容器里，700pt 高度下也能完整访问全部页面。
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("常用", "General"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.top, 2)
                        .padding(.bottom, 4)

                    ForEach(Section.common) { item in
                        sidebarRow(item)
                    }

                    developerGroupHeader

                    if developerExpanded {
                        ForEach(Section.developer) { item in
                            sidebarRow(item)
                        }
                    }
                }
                .padding(.trailing, 2)
                .padding(.bottom, 4)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .scrollIndicators(.automatic)

            Text(L10n.t("本地优先 · 数据留在本机", "Local-first · data stays on this Mac"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 10)
                .padding(.top, 6)
        }
        .padding(14)
        .frame(width: 196)
        .background(.ultraThinMaterial)
    }

    private func sidebarRow(_ item: Section) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                section = item
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .frame(width: 17)
                Text(item.title)
                    .font(.callout)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                section == item ? HiveTheme.amber.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .foregroundStyle(section == item ? HiveTheme.amberDeep : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var developerGroupHeader: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) { developerExpanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: 9, weight: .semibold))
                    Text(L10n.t("开发者选项", "Developer options"))
                        .font(.caption2.weight(.semibold))
                    Text("7")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: developerExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(HiveTheme.amberDeep)

                Text(developerExpanded
                     ? L10n.t("高级能力，日常使用无需修改", "Advanced features — usually no changes needed")
                     : L10n.t("高级能力，默认收起 · 点击展开", "Advanced features · collapsed by default · click to expand"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.top, 11)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(HiveTheme.hairline)
                    .frame(height: 1)
                    .padding(.horizontal, 4)
            }
        }
        .buttonStyle(.plain)
        .help(developerExpanded
              ? L10n.t("收起开发者选项", "Collapse developer options")
              : L10n.t("展开开发者选项（规则、自动化、产物台账、供应链、MCP、技能、网关）", "Expand developer options (rules, automations, artifact ledger, supply chain, MCP, skills, gateway)"))
        .accessibilityLabel(L10n.t("开发者选项，\(developerExpanded ? "已展开" : "已折叠")", "Developer options, \(developerExpanded ? "expanded" : "collapsed")"))
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .appearance:
            appearanceSettings
        case .artifacts:
            artifactSettings
        case .models:
            ModelsSettingsView()
        case .agent:
            agentSettings
        case .tools:
            ToolsSettingsView()
        case .personas:
            PersonaSettingsView()
        case .account:
            LocalAccountView()
        case .rules:
            ProjectRulesSettingsView()
        case .automations:
            AutomationSettingsView()
        case .cost:
            CostSettingsView()
        case .ledger:
            ArtifactLedgerView()
        case .supplyChain:
            SupplyChainView()
        case .team:
            TeamView()
        case .mcp:
            MCPSettingsView()
        case .skills:
            SkillsSettingsView()
        case .gateway:
            GatewaySettingsView()
        case .memory:
            memorySettings
        case .help:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(L10n.t("完整帮助文档（HTML）", "Full help (HTML)"), systemImage: "book")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        HelpDocumentation.open(anchor: "overview", language: appLanguage)
                    } label: {
                        Label(L10n.t("打开完整帮助", "Open full help"), systemImage: "arrow.up.right.square")
                    }
                    .controlSize(.small)
                    HelpHintButton(anchor: "help")
                }
                HelpSettingsView()
            }
        case .about:
            aboutSettings
        }
    }

    // MARK: - 外观

    private var appearanceSettings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text(L10n.t("外观", "Appearance"))
                        .font(.title2.weight(.bold))
                    HelpHintButton(anchor: "appearance")
                    Spacer()
                }

                // Language switch (default English). Detailed help lives in the HTML docs.
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(L10n.t("界面语言", "Language"))
                                .font(.callout.weight(.semibold))
                            HelpHintButton(anchor: "language")
                        }
                        Text(L10n.t("默认 English；可在首次引导或此处切换。全部界面文案会立即切换语言。",
                                    "Default English. Switch here or in the onboarding flow. All interface text updates immediately."))
                            .font(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Picker("Language", selection: Binding(
                        get: { state.appLanguage },
                        set: { state.setAppLanguage($0) }
                    )) {
                        Text("English").tag("en")
                        Text("中文").tag("zh")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 170)
                }
                .hiveCard(padding: 12)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("主题", "Theme"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker(L10n.t("主题", "Theme"), selection: $appearance) {
                        ForEach(HiveAppearance.allCases) { item in
                            Text(item.title).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .hiveCard(padding: 14)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L10n.t("液态玻璃强度", "Liquid glass intensity"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((glassIntensity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(HiveTheme.amberDeep)
                    }
                    Slider(value: $glassIntensity, in: 0...1)
                        .tint(HiveTheme.amberDeep)
                    HStack {
                        Text(L10n.t("轻", "Light"))
                        Spacer()
                        Text(L10n.t("Apple 桌面卡片", "Apple desktop card"))
                        Spacer()
                        Text(L10n.t("强", "Strong"))
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    Text(L10n.t("推荐 0.55 接近 Apple 桌面卡片强度;调高会增加高光与折射,不影响正文对比度。", "Recommended 0.55 matches the Apple desktop card look; raising it increases highlights and refraction without affecting body-text contrast."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .hiveCard(padding: 14)

                ZStack {
                    HiveBackground()
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            HiveMark(size: 26)
                            Text(L10n.t("实时玻璃预览", "Live glass preview"))
                                .font(.headline)
                            Spacer()
                        }
                        Text(L10n.t("这是一段正文。调节强度时,卡片的高光、边缘折射和阴影会实时变化。", "This is body text. As you adjust intensity, the card’s highlights, edge refraction, and shadow update in real time."))
                            .font(.callout)
                            .foregroundStyle(.primary)
                        Text(L10n.t("正文保持不透明,玻璃只作用于背景层。", "Body text stays opaque; glass only affects the background layer."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .hiveCard(padding: 18, corner: 18)
                    .padding(18)
                }
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(HiveTheme.hairline, lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.t("侧栏宽度", "Sidebar width"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(sidebarWidth)) pt")
                            .font(.caption.monospacedDigit())
                    }
                    Slider(value: $sidebarWidth, in: 200...360)
                        .tint(HiveTheme.amberDeep)
                    Text(L10n.t("也可以直接拖动侧栏右边缘调整,宽度会自动保存。", "You can also drag the right edge of the sidebar; the width is saved automatically."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .hiveCard(padding: 14)

                Toggle(isOn: $showUsageBar) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("显示底部 Token 用量栏", "Show bottom token usage bar"))
                            .font(.callout)
                        Text(L10n.t("关闭后隐藏底部的 token、缓存命中、轮数与工具调用统计。", "When off, hides the bottom token, cache-hit, round, and tool-call statistics."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .hiveCard(padding: 14)

                Button(L10n.t("恢复默认外观", "Reset appearance to defaults")) {
                    appearance = HiveAppearance.system.rawValue
                    glassIntensity = HiveTheme.defaultGlassIntensity
                    sidebarWidth = HiveTheme.defaultSidebarWidth
                    showUsageBar = true
                }
                .buttonStyle(.bordered)
            }
            .padding(.trailing, 8)
        }
    }

    // MARK: - 产物打开方式

    private var artifactSettings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("产物打开方式", "Artifact opening behavior"))
                        .font(.title2.weight(.bold))
                    Text(L10n.t("Agent 交付文件后,点击消息下方的玻璃卡片会按这里的设置打开。", "When the Agent delivers a file, clicking the glass card under the message opens it according to these settings."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 0) {
                    ForEach(Array(ArtifactKind.allCases.enumerated()), id: \.element.id) { index, kind in
                        HStack(spacing: 10) {
                            Image(systemName: kind.icon)
                                .frame(width: 20)
                                .foregroundStyle(HiveTheme.amberDeep)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.title)
                                    .font(.callout)
                                Text(defaultHint(kind))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: artifactModeBinding(kind)) {
                                ForEach(ArtifactOpenMode.allCases) { mode in
                                    Label(mode.title, systemImage: mode.icon).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        if index < ArtifactKind.allCases.count - 1 {
                            Divider().padding(.leading, 42)
                        }
                    }
                }
                .hiveCard(padding: 4, corner: 12)

                HStack {
                    Text(L10n.t("网页使用内置 WKWebView;PDF/Office/图片使用 QuickLook;文本和代码使用内置文本查看器。", "Web pages use the built-in WKWebView; PDF/Office/images use QuickLook; text and code use the built-in text viewer."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("全部恢复右侧边栏", "Reset all to right sidebar")) {
                        for kind in ArtifactKind.allCases {
                            ArtifactPreferences.set(.sidebar, for: kind)
                            artifactModes[kind] = .sidebar
                        }
                    }
                }
            }
            .padding(.trailing, 8)
        }
    }

    @State private var artifactModes: [ArtifactKind: ArtifactOpenMode] = [:]

    private func artifactModeBinding(_ kind: ArtifactKind) -> Binding<ArtifactOpenMode> {
        Binding(
            get: { artifactModes[kind] ?? ArtifactPreferences.mode(for: kind) },
            set: { mode in
                artifactModes[kind] = mode
                ArtifactPreferences.set(mode, for: kind)
            }
        )
    }

    private func defaultHint(_ kind: ArtifactKind) -> String {
        switch kind {
        case .html: return L10n.t("内置浏览器渲染 HTML", "Built-in browser renders HTML")
        case .pdf, .office: return L10n.t("内置 QuickLook 文档查看器", "Built-in QuickLook document viewer")
        case .image: return L10n.t("内置图片预览", "Built-in image preview")
        case .text, .code: return L10n.t("内置文本 / 代码查看器", "Built-in text / code viewer")
        case .other: return L10n.t("QuickLook 或系统默认", "QuickLook or system default")
        }
    }

    // MARK: - 记忆

    private var memorySettings: some View {
        MemoryListView()
            .environment(state)
            .onAppear {
                state.loadMemories()
            }
    }

    // MARK: - Agent

    private var agentSettings: some View {
        AgentSettingsView(state: state)
    }

    // MARK: - 关于

    private var aboutSettings: some View {
        VStack(spacing: 12) {
            HiveMark(size: 62)
            Text("HIVE's Harness")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text(L10n.t("Beta 0.1.0 · 本地优先的 macOS 智能体", "Beta 0.1.0 · Local-first macOS agent"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(L10n.t("首个公开测试版 · 核心:HiveHarnessCore v\(HiveHarnessCore.version)", "First public beta · Core: HiveHarnessCore v\(HiveHarnessCore.version)"))
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text(L10n.t("人格 · 记忆 · MCP · Skills · 插件市场 · 本地网关", "Personas · Memory · MCP · Skills · Marketplace · Local gateway"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            if let url = URL(string: "https://github.com/JohnWick6999/HIVEs-Harness") {
                Link(destination: url) {
                    Label(L10n.t("GitHub · 发布与文档", "GitHub · Releases & docs"), systemImage: "arrow.up.right.square")
                }
                .font(.caption)
                .tint(HiveTheme.amberDeep)
                .padding(.top, 4)
            }
            Text(L10n.t("Beta 软件可能存在不稳定与不兼容变更;升级前请备份数据。", "Beta software may be unstable or change incompatibly; back up your data before upgrading."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AgentSettingsView: View {
    @Bindable var state: AppState

    var body: some View {
        Form {
            Section(L10n.t("默认行为", "Default behavior")) {
                Picker(L10n.t("默认人格", "Default persona"), selection: $state.selectedPersona) {
                    ForEach(state.availablePersonas) { persona in
                        Text("\(L10n.builtinDisplayText(persona.meta.name)) (\(persona.id))")
                            .tag(persona.id)
                    }
                }
                Stepper(
                    L10n.t("最大工具轮数:\(state.config.agent.maxRounds)", "Max tool rounds: \(state.config.agent.maxRounds)"),
                    value: $state.config.agent.maxRounds,
                    in: 1...40
                )
                Toggle(L10n.t("成功后自动提炼技能提案", "Automatically distill skill proposals after success"), isOn: $state.config.agent.autoEvolveSkills)
                Toggle(L10n.t("工具写入 Swift 后自动诊断（SourceKit-LSP）", "Auto-diagnose after tools write Swift (SourceKit-LSP)"), isOn: $state.config.agent.autoDiagnosticsEnabled)
                Text(L10n.t("默认开启。写入/修改 Swift 文件后运行本地 SourceKit-LSP,把错误/警告回填给 Agent 并写入诊断运行事件;服务不可用时静默跳过。", "On by default. After writing or modifying a Swift file, runs local SourceKit-LSP and feeds errors/warnings back to the Agent and into a diagnostics run event; silently skipped when the service is unavailable."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker(L10n.t("主动提问", "Proactive questions"), selection: $state.config.agent.clarificationMode) {
                    ForEach(ClarificationMode.allCases, id: \.rawValue) { mode in
                        Text(mode.uiTitle).tag(mode)
                    }
                }
                Text(state.config.agent.clarificationMode.uiDetail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.t("Hooks / 本地自动化", "Hooks / local automation")) {
                Toggle(L10n.t("启用工作区 Hooks（N6）", "Enable workspace hooks (N6)"), isOn: $state.config.agent.hooksEnabled)
                Text(L10n.t("""
                默认关闭。开启后才会读取工作区 .hive/hooks.json(enabled=true),在 run.start / run.finish / run.error / tool.after / file.write / git.commit 事件后执行受控命令。
                命令仍经过 .hive/policy.json 白名单 + Seatbelt;不在白名单的命令需要审批;全部写入运行台账。
                """, "\n                Off by default. When enabled, the workspace .hive/hooks.json (enabled=true) is read and controlled commands run after run.start / run.finish / run.error / tool.after / file.write / git.commit events.\n                Commands still go through .hive/policy.json allowlists + Seatbelt; commands outside the allowlist require approval; everything is written to the run ledger.\n                "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Section(L10n.t("受控浏览器（N8）", "Controlled browser (N8)")) {
                Toggle(L10n.t("启用受控浏览器（browser_open）", "Enable controlled browser (browser_open)"), isOn: $state.config.agent.browserEnabled)
                Text(L10n.t("""
                默认关闭。还需工作区 .hive/browser.json 设置 "enabled": true 与 allowed_domains。仅完全控制模式可用;每次 browser_open / browser_interact 都重新审批(不复用租约);只访问 allowlist 内公网地址,所有导航/重定向/子请求经 CDP Fetch 拦截,localhost/私网/非白名单域名一律阻断;独立临时 Chrome profile;禁止下载;截图保存在应用支持目录 browser/artifacts。browser_interact 支持 click/type/press/wait/scroll 多步交互,审批展示会隐藏输入文本。
                """, "\n                Off by default. The workspace .hive/browser.json must also set \"enabled\": true and allowed_domains. Only available in Full control mode; every browser_open / browser_interact is approved afresh (no lease reuse); only public addresses inside the allowlist are reachable, and all navigations/redirects/subrequests are intercepted via CDP Fetch, blocking localhost/private networks/non-allowlisted domains. Separate temporary Chrome profile; downloads are blocked; screenshots are saved under the app support directory browser/artifacts. browser_interact supports multi-step click/type/press/wait/scroll interactions; approval display hides typed text.\n                "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Section(L10n.t("存储", "Storage")) {
                LabeledContent(L10n.t("工作区", "Workspace")) {
                    Text(state.workspace.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                LabeledContent(L10n.t("数据库", "Database")) {
                    Text(state.store.status()["path"] ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button(L10n.t("保存", "Save")) {
                        state.saveConfig()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}
