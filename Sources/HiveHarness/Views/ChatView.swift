import AppKit
import SwiftUI
import HiveHarnessCore

struct ChatView: View {
    @Environment(AppState.self) private var state
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage
    @State private var input = ""

    private func tr(_ zh: String, _ en: String) -> String { L10n.t(zh, en, language: appLanguage) }
    @State private var pendingAttachments: [FileAttachment] = []
    @State private var showModelPanel = false
    @State private var showSettings = false
    @State private var showMarketplace = false
    @State private var showWorkbench = false
    @State private var showRunHistory = false
    @State private var showBackgroundTasks = false
    @State private var showContext = false
    @State private var showTaskBoard = false
    @AppStorage("sidebarExpanded") private var sidebarExpanded = true
    @AppStorage(HiveTheme.appearanceKey) private var appearance = HiveAppearance.system.rawValue
    @AppStorage(HiveTheme.showUsageBarKey) private var showUsageBar = true
    @FocusState private var composerFocused: Bool
    @State private var showUsage = false
    @State private var scrollRequest: ScrollRequest?
    @State private var scrollPosition: UUID?
    @State private var activeTurnID: UUID?
    @State private var showJumpToLatest = false
    @State private var scrollToLatestToken = 0
    @State private var artifactPreview: Artifact?
    @State private var artifactWindow: Artifact?
    @State private var showArtifactMenu = false

    var body: some View {
        @Bindable var state = state
        ZStack {
            HiveBackground()
            HStack(spacing: 0) {
                SidebarView(
                    expanded: $sidebarExpanded,
                    onMarketplace: { showMarketplace = true },
                    onWorkbench: { showWorkbench = true },
                    onRuns: { showRunHistory = true },
                    onBackground: { showBackgroundTasks = true },
                    onSettings: { showSettings = true }
                )
                VStack(spacing: 0) {
                    header
                ZStack(alignment: .leading) {
                    messageList
                        .overlay(alignment: .topTrailing) {
                            if showJumpToLatest {
                                Button {
                                    activeTurnID = state.conversationTurns.last?.id
                                    scrollToLatestToken += 1
                                    showJumpToLatest = false
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(HiveTheme.amberDeep)
                                        .frame(width: 32, height: 32)
                                        .hiveGlass(
                                            corner: 16,
                                            tint: HiveTheme.amber.opacity(0.08),
                                            interactive: true
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(L10n.t("回到最新对话", "Back to latest message"))
                                .padding(.top, 12)
                                .padding(.trailing, 22)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    let turns = state.conversationTurns
                    if !turns.isEmpty {
                        ConversationRail(turns: turns, activeTurnID: activeTurnID) { id in
                            activeTurnID = id
                            scrollRequest = ScrollRequest(
                                messageID: id,
                                nonce: (scrollRequest?.nonce ?? 0) + 1
                            )
                        }
                        .padding(.leading, 4)
                        .zIndex(10)
                    }
                }
                if let question = state.pendingQuestion {
                    HiveQuestionCard(
                        question: question,
                        onAnswer: { state.resolveQuestion($0) },
                        onSkip: { state.resolveQuestion(.cancelled) }
                    )
                    .id(question.id)
                    .animation(.spring(response: 0.35, dampingFraction: 0.86), value: question.id)
                }
                if let approval = state.pendingApproval {
                    approvalBar(approval)
                }
                inputBar
                if showUsageBar {
                    usageBar
                }
                }
                if let artifactPreview {
                    Rectangle()
                        .fill(HiveTheme.hairline)
                        .frame(width: 1)
                    ArtifactPreviewPanel(artifact: artifactPreview) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            self.artifactPreview = nil
                        }
                    }
                    .frame(width: 430)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: artifactPreview?.id)
        }
        .id(appLanguage)
        .onAppear {
            if activeTurnID == nil {
                activeTurnID = state.conversationTurns.last?.id
            }
        }
        .onChange(of: state.messages.count) { _, _ in
            if !showJumpToLatest {
                activeTurnID = state.conversationTurns.last?.id
            }
        }
        .onChange(of: showJumpToLatest) { _, scrolledUp in
            if !scrolledUp {
                activeTurnID = state.conversationTurns.last?.id
            }
        }
        .onChange(of: scrollPosition) { _, visibleID in
            // 用户自然滚动时,按当前可见消息反推所属轮次。
            if let visibleID, let turnID = turnID(containing: visibleID) {
                activeTurnID = turnID
            }
        }
        .preferredColorScheme(HiveAppearance(rawValue: appearance)?.colorScheme)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(isPresented: $showMarketplace) {
            MarketplaceView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(isPresented: $showWorkbench) {
            WorkbenchView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(isPresented: $showRunHistory) {
            RunHistoryView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(isPresented: $state.showPluginStudio) {
            PluginStudioView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(isPresented: $showBackgroundTasks) {
            AgentBackgroundTasksView()
                .environment(state)
                .id(appLanguage)
        }
        .sheet(item: $artifactWindow) { artifact in
            ArtifactPreviewPanel(artifact: artifact) { artifactWindow = nil }
                .id(appLanguage)
                .frame(width: 820, height: 640)
        }
        .tint(HiveTheme.amberDeep)
        .environment(\.locale, Locale(identifier: appLanguage == "zh" ? "zh_CN" : "en_US"))
        .onChange(of: state.pendingDraft) { _, draft in
            guard let draft else { return }
            input = draft
            state.pendingDraft = nil
        }
    }

    // MARK: - 头部

    private var showsTaskPill: Bool {
        TaskPanelPolicy.shouldShow(items: state.taskPlan.items, isBusy: state.isBusy)
    }

    private var taskProgressText: String {
        let visible = TaskPanelPolicy.visibleItems(state.taskPlan.items)
        let done = visible.filter { $0.status == .completed }.count
        return "\(done)/\(visible.count)"
    }

    private var header: some View {
        HStack(spacing: 9) {
            Menu {
                ForEach(state.availablePersonas) { persona in
                    Button {
                        state.selectPersona(persona.id)
                    } label: {
                        if persona.id == state.selectedPersona {
                            Label(L10n.builtinDisplayText(persona.meta.name), systemImage: "checkmark")
                        } else {
                            Text(L10n.builtinDisplayText(persona.meta.name))
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.crop.circle")
                    Text(personaName)
                        .fontWeight(.medium)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .hiveGlass(corner: 999, tint: HiveTheme.amber.opacity(0.04), interactive: true)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            sessionMenu

            Spacer()

            Button {
                showTaskBoard.toggle()
            } label: {
                HStack(spacing: 4) {
                    // 使用系统确实存在的 SF Symbol;checklist.badge.plus 在当前系统不存在会渲染空白。
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                    if showsTaskPill {
                        Text(taskProgressText)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                    } else {
                        Text(tr("任务", "Tasks"))
                            .font(.caption2)
                    }
                }
                .foregroundStyle(showsTaskPill ? HiveTheme.amberDeep : Color.secondary)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .hiveGlass(corner: 8, tint: HiveTheme.amber.opacity(showsTaskPill ? 0.08 : 0.02), interactive: true)
            }
            .buttonStyle(.plain)
            .help(showsTaskPill ? tr("任务看板：点击查看/编辑任务", "Task board: view/edit tasks") : tr("任务看板：点击添加任务", "Task board: add tasks"))
            .accessibilityLabel(tr("任务看板", "Task board") + " \(taskProgressText)")
            .popover(isPresented: $showTaskBoard, arrowEdge: .bottom) {
                TaskForecastPanel(forceExpanded: true)
                    .padding(4)
            }

            Button {
                showArtifactMenu.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(tr("预览", "Preview"))
                        .font(.caption2)
                }
                .foregroundStyle(artifactPreview == nil ? Color.secondary : HiveTheme.amberDeep)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .hiveGlass(
                    corner: 8,
                    tint: HiveTheme.amber.opacity(artifactPreview == nil ? 0.02 : 0.08),
                    interactive: true
                )
            }
            .buttonStyle(.plain)
            .help(tr("预览产物", "Preview artifacts"))
            .popover(isPresented: $showArtifactMenu, arrowEdge: .bottom) {
                artifactMenu
            }

            if state.isBusy {
                ProgressView()
                    .controlSize(.small)
                Text(tr("思考中…", "Thinking…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .hiveGlass(corner: 0, tint: HiveTheme.amber.opacity(0.025))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(HiveTheme.hairline)
                .frame(height: 1)
        }
    }

    private var personaName: String {
        L10n.builtinDisplayText(state.availablePersonas.first { $0.id == state.selectedPersona }?.meta.name ?? state.selectedPersona)
    }

    // MARK: - 会话

    private var sessionMenu: some View {
        Menu {
            Button(tr("新建会话", "New chat")) { state.newSession() }
            Divider()
            ForEach(state.sessions) { session in
                Button {
                    state.selectSession(session.id)
                } label: {
                    if session.id == state.currentThreadID {
                        Label(session.title, systemImage: "checkmark")
                    } else {
                        Text(session.title)
                    }
                }
            }
            Divider()
            Button(tr("分叉当前会话", "Fork current chat")) { state.forkCurrentSession() }
            Button(tr("撤销上一轮", "Undo last turn")) { state.undoLastTurn() }
            Button(tr("清空当前会话", "Clear current chat")) { state.clearCurrentSession() }
            Button(tr("删除当前会话", "Delete current chat"), role: .destructive) { state.deleteCurrentSession() }
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(tr("会话", "Chats"))
    }

    // MARK: - 工作模式与审批

    private var modeMenu: some View {
        Menu {
            ForEach(WorkMode.allCases, id: \.rawValue) { mode in
                Button {
                    Task { await state.setWorkMode(mode) }
                } label: {
                    if mode == state.config.agent.workMode {
                        Label(mode.uiTitle, systemImage: "checkmark")
                    } else {
                        Text(mode.uiTitle)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: modeIcon)
                Text(state.config.agent.workMode.uiTitle)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(modeColor.opacity(0.12), in: Capsule())
            .foregroundStyle(modeColor)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(state.config.agent.workMode.uiDetail)
    }

    private var modeIcon: String {
        switch state.config.agent.workMode {
        case .chat: return "bubble.left"
        case .sandbox: return "lock.shield"
        case .full: return "exclamationmark.shield"
        }
    }

    private var modeColor: Color {
        switch state.config.agent.workMode {
        case .chat: return .blue
        case .sandbox: return .green
        case .full: return .orange
        }
    }

    private func approvalBar(_ request: ApprovalRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.orange)
                Text(request.subject ?? request.kind.uiTitle)
                    .font(.caption.weight(.semibold))
                Spacer()
            }
            Text(L10n.approvalDetail(request.detail))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(8)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button(tr("拒绝", "Deny")) { state.resolveApproval(.reject) }
                    .keyboardShortcut(.cancelAction)
                Button(tr("允许 10 分钟", "Allow for 10 min")) { state.resolveApproval(.always) }
                    .help(L10n.t("仅对当前工具和同一目标（命令 / host / 路径）生效 10 分钟；切换模式、会话或重启后失效", "Valid for 10 minutes for the current tool and the same target (command / host / path); cleared when switching mode or conversation, or after restart."))
                Button(tr("允许一次", "Allow once")) { state.resolveApproval(.once) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .hiveCard(padding: 10, corner: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.orange.opacity(0.25), lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 上下文用量

    private var contextIndicator: some View {
        Group {
            if state.contextState.contextLimit > 0 {
                Button {
                    showContext.toggle()
                } label: {
                    HStack(spacing: 5) {
                        ZStack {
                            Circle()
                                .stroke(.quaternary, lineWidth: 2.5)
                            Circle()
                                .trim(from: 0, to: contextTrim)
                                .stroke(usageColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 16, height: 16)
                        Text(contextPercentText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(state.contextState.isActualUsage ? L10n.t("上下文用量(模型实际 usage)", "Context usage (actual model usage)") : L10n.t("上下文用量(本地估算)", "Context usage (local estimate)"))
                .popover(isPresented: $showContext, arrowEdge: .bottom) {
                    contextPopover
                }
            }
        }
    }

    private var contextPercentText: String {
        let value = state.contextState.displayPercent
        if value <= 0 { return "0%" }
        if value < 0.1 { return "<0.1%" }
        if value < 1 { return String(format: "%.1f%%", value) }
        return "\(Int(value.rounded()))%"
    }

    private var contextTrim: CGFloat {
        let value = state.contextState.displayPercent
        guard state.contextState.displayTokens > 0 else { return 0 }
        // 100M 窗口下 0.02% 的圆弧几乎不可见;保留一个最小可见弧。
        return min(1, max(0.006, value / 100))
    }

    private var usageColor: Color {
        let usage = state.contextState.displayPercent
        if usage >= 85 { return .red }
        if usage >= 60 { return .orange }
        return .accentColor
    }

    private func memorySourceLabel(_ kind: String) -> String {
        switch kind {
        case "auto": return tr("自动捕获", "Auto-captured")
        case "tool": return tr("工具写入", "Tool-written")
        default: return tr("手动添加", "Added manually")
        }
    }

    private var contextPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("上下文用量", "Context usage"))
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text(L10n.t("模型", "Model"))
                    Text(state.contextState.model.isEmpty ? state.config.llm.model : state.contextState.model)
                }
                GridRow {
                    Text(L10n.t("窗口", "Window"))
                    Text("\(state.contextState.contextLimit) tokens")
                }
                GridRow {
                    Text(L10n.t("可用预算", "Available budget"))
                    Text("\(state.contextState.budget) tokens")
                }
                if let actual = state.contextState.actualPromptTokens, actual > 0 {
                    GridRow {
                        Text(L10n.t("上次请求实际", "Last request actual"))
                        Text("\(actual) prompt + \(state.contextState.actualCompletionTokens ?? 0) output")
                            .monospacedDigit()
                    }
                }
                GridRow {
                    Text(L10n.t("本地估算", "Local estimate"))
                    Text("\(state.contextState.estimatedTokens) tokens")
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("显示占用", "Displayed usage"))
                    Text("\(state.contextState.displayTokens.formatted()) / \(state.contextState.contextLimit.formatted()) · \(contextPercentText)")
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("摘要覆盖", "Summary covers"))
                    Text(L10n.t("\(state.contextState.coveredCount) 条消息", "\(state.contextState.coveredCount) messages"))
                }
            }
            .font(.caption)

            Text(state.contextState.isActualUsage
                 ? L10n.t("圆环优先使用模型返回的真实 prompt token;本地估算仅作兜底。", "The ring prefers real prompt tokens returned by the model; the local estimate is only a fallback.")
                 : L10n.t("当前模型未返回 usage,圆环使用本地估算;下一条消息后会自动校准。", "The current model returned no usage, so the ring uses the local estimate; it will calibrate after the next message."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if state.contextState.prunedTools > 0 {
                Text(L10n.t("本轮节选 \(state.contextState.prunedTools) 条超长工具结果", "This turn trimmed \(state.contextState.prunedTools) oversized tool results"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let bill = state.contextState.bill {
                Divider()
                HStack(spacing: 6) {
                    Text("Context Bill")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(bill.totalTokens.formatted()) tokens")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(bill.sections) { section in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: section.symbol)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 14)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        Text(L10n.contextSectionTitle(id: section.id, raw: section.title))
                                            .font(.caption)
                                        if section.count > 0 {
                                            Text("\(section.count)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if !section.detail.isEmpty {
                                        Text(L10n.contextSectionDetail(section.detail))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Text("\(section.tokens.formatted())")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
                if let receipts = bill.memoryReceipts, !receipts.isEmpty {
                    Text(L10n.t("记忆注入来源", "Memory injection sources"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(receipts) { receipt in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(receipt.contentPreview)
                                .font(.caption2)
                                .lineLimit(2)
                            HStack(spacing: 6) {
                                Text(memorySourceLabel(receipt.sourceKind))
                                Text(L10n.t("置信 \(Int(receipt.confidence * 100))%", "Confidence \(Int(receipt.confidence * 100))%"))
                                if let score = receipt.score {
                                    Text(String(format: L10n.t("分 %.2f", "score %.2f"), score))
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        }
                    }
                }
                Text(L10n.t("最近一次请求的模型可见上下文账单;本地估算,用于解释模型为何看到这些内容。", "Model-visible context bill for the last request; a local estimate that explains why the model saw this content."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            if state.contextState.hasCompaction {
                Text(L10n.t("压缩摘要", "Compaction summary"))
                    .font(.caption.weight(.semibold))
                ScrollView {
                    Text(state.contextState.summary)
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 170)
                Text(L10n.t("原始消息仍完整保存在会话历史中;关闭提示后不会丢失。", "Original messages remain intact in the conversation history; closing this notice loses nothing."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.t("尚未触发压缩。达到可用预算的 85% 时,会保留最近两轮并自动生成交接摘要。", "Compaction has not been triggered. At 85% of the available budget, the latest two rounds are kept and a handoff summary is generated automatically."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 380)
    }

    // MARK: - 消息列表

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if state.messages.isEmpty {
                        emptyHint
                            .frame(minHeight: 500)
                    }
                    ForEach(state.messages) { message in
                        MessageRow(
                            message: message,
                            assistantName: personaName,
                            onOpenArtifact: openArtifact
                        )
                        .id(message.id)
                    }
                    if !state.lastToolTrace.isEmpty {
                        toolTraceRow
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.leading, 56)
                .padding(.trailing, 18)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .scrollTargetLayout()
            }
            .scrollPosition(id: $scrollPosition, anchor: .top)
            .modifier(ScrollBottomObserver(scrolledUp: $showJumpToLatest))
            .background(ScrollbarAutohide())
            .onChange(of: state.messages.last?.content.plainText) {
                withAnimation {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: scrollToLatestToken) { _, _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: scrollRequest) { _, request in
                guard let request else { return }
                // 等 LazyVStack 完成一次布局后再滚动;连续点击同一轮也能再次触发。
                DispatchQueue.main.async {
                    scrollPosition = request.messageID
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(request.messageID, anchor: .top)
                    }
                }
            }
        }
    }

    /// 当前可见消息所属的对话轮次(assistant/tool 消息归到最近的 user 轮)。
    private func turnID(containing messageID: UUID) -> UUID? {
        ConversationTurnBuilder.turnID(containing: messageID, in: state.messages)
    }

    private var emptyHint: some View {
        VStack(spacing: 18) {
            HiveMark(size: 58)
            VStack(spacing: 6) {
                Text(tr("把任务交给 HIVE", "Give HIVE a task"))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text(tr("描述目标,HIVE 会判断是否需要工具、计划或向你提问。", "Describe the goal. HIVE decides whether it needs tools, a plan, or to ask you."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { _, item in
                    Button {
                        input = tr(item.promptZh, item.promptEn)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Image(systemName: item.icon)
                                    .foregroundStyle(HiveTheme.amberDeep)
                                Text(tr(item.titleZh, item.titleEn))
                                    .font(.callout.weight(.semibold))
                            }
                            Text(tr(item.promptZh, item.promptEn))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .hiveGlass(corner: 12, tint: HiveTheme.amber.opacity(0.025), interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 520)
            Text(tr("云端模型需要 API Key;本地 Ollama 模型无需 Key,也可使用本地回退模式。", "Cloud models need an API key; local Ollama models need none. A local fallback mode is also available."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private static let suggestions: [(icon: String, titleZh: String, titleEn: String, promptZh: String, promptEn: String)] = [
        ("chevron.left.forwardslash.chevron.right", "审查代码", "Review code", "审查当前工作区的代码,指出风险并给出可执行的修复建议。", "Review the current workspace code, flag risks, and suggest actionable fixes."),
        ("map", "规划项目", "Plan a project", "帮我把这个目标拆成可执行的里程碑、任务和风险清单。", "Break this goal into executable milestones, tasks and a risk list."),
        ("magnifyingglass", "调研主题", "Research a topic", "调研这个主题,优先一手来源,给出结论、证据和未知项。", "Research this topic from primary sources; give conclusions, evidence and open questions."),
        ("text.quote", "整理材料", "Summarize material", "把下面的材料整理成结构清晰的简报,保留关键事实。", "Turn the material below into a clear brief, keeping the key facts."),
    ]

    private var toolTraceRow: some View {
        let summary = ToolTraceSummary.grouped(state.lastToolTrace)
        return HStack(spacing: 6) {
            Image(systemName: "wrench.and.screwdriver")
                .foregroundStyle(HiveTheme.amberDeep)
            Text(L10n.t("调用了 \(summary.count) 个工具", "Called \(summary.count) tools"))
                .fontWeight(.medium)
            if !summary.isEmpty {
                Text(summary.map { item in
                    item.count > 1 ? "\(item.name) ×\(item.count)" : item.name
                }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .hiveGlass(corner: 999, tint: HiveTheme.amber.opacity(0.05))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 输入栏

    private var inputBar: some View {
        VStack(spacing: 6) {
            VStack(spacing: 8) {
                if !pendingAttachments.isEmpty {
                    attachmentStrip
                }

                HStack(alignment: .bottom, spacing: 10) {
                    TextField(tr("交给 HIVE 一个任务…", "Give HIVE a task…"), text: $input, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(.body, design: .rounded))
                        .lineLimit(1...6)
                        .focused($composerFocused)
                        .onSubmit {
                            send()
                        }
                        .disabled(state.isBusy)

                    if state.isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.trailing, 2)
                    }

                }

                HStack(spacing: 8) {
                    Button(action: pickFiles) {
                        Image(systemName: "paperclip")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HiveTheme.amberDeep)
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tr("上传文件(最多 12 个,单个 30MB)", "Upload files (up to 12, 30MB each)"))

                    modeMenu

                    Spacer(minLength: 0)

                    contextIndicator
                    modelPicker
                    sendButton
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .hiveGlass(
                corner: HiveTheme.composerCorner,
                tint: HiveTheme.amber.opacity(0.055),
                interactive: true
            )
            .overlay(
                RoundedRectangle(cornerRadius: HiveTheme.composerCorner, style: .continuous)
                    .stroke(
                        composerFocused ? HiveTheme.amber.opacity(0.55) : HiveTheme.hairline,
                        lineWidth: composerFocused ? 1.5 : 1
                    )
            )
            .shadow(color: .black.opacity(0.16), radius: 18, y: 5)

            HStack(spacing: 4) {
                Text(tr("Enter 发送 · Shift+Enter 换行", "Enter to send · Shift+Enter for a new line"))
                Spacer()
                Text(tr("\(input.count) 字", "\(input.count) chars"))
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .hiveGlass(corner: 0, tint: HiveTheme.amber.opacity(0.02))
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(
                    sendDisabled
                        ? AnyShapeStyle(Color.secondary.opacity(0.25))
                        : AnyShapeStyle(HiveTheme.gradient),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .disabled(sendDisabled)
        .help(tr("发送 (Enter)", "Send (Enter)"))
    }

    private var sendDisabled: Bool {
        state.isBusy || (input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pendingAttachments.isEmpty)
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pendingAttachments) { file in
                    HStack(spacing: 4) {
                        Image(systemName: "doc.text")
                            .font(.caption2)
                            .foregroundStyle(HiveTheme.amberDeep)
                        Text(file.name)
                            .font(.caption2)
                            .lineLimit(1)
                        Button {
                            pendingAttachments.removeAll { $0.id == file.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .hiveGlass(corner: 7, tint: HiveTheme.amber.opacity(0.04))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modelPicker: some View {
        Button {
            showModelPanel.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "cpu")
                    .font(.system(size: 9))
                Text(state.activeModelName)
                    .font(.system(size: 9, weight: .medium))
                    .lineLimit(1)
                Text(state.config.agent.reasoningEffort.uiTitle)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(reasoningColor(state.config.agent.reasoningEffort))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        reasoningColor(state.config.agent.reasoningEffort).opacity(0.14),
                        in: Capsule()
                    )
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .hiveGlass(corner: 6, tint: HiveTheme.amber.opacity(0.02), interactive: true)
        }
        .buttonStyle(.plain)
        .help(L10n.t("模型与推理强度", "Model and reasoning effort"))
        .popover(isPresented: $showModelPanel, arrowEdge: .bottom) {
            modelPanel
        }
    }

    private var modelPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("模型与推理", "Model & reasoning"))
                        .font(.headline)
                    Text(L10n.t("所有可用模型 · 选择即设为首选", "All available models · selecting one sets it as preferred"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("完成", "Done")) { showModelPanel = false }
                    .font(.caption)
            }

            VStack(spacing: 3) {
                ForEach(state.selectableModels) { model in
                    Button {
                        state.selectModel(model.id)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: model.id == state.activeModelID
                                  ? "checkmark.circle.fill"
                                  : "circle")
                                .foregroundStyle(model.id == state.activeModelID
                                                 ? HiveTheme.amberDeep
                                                 : Color.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L10n.displayModelName(model.name))
                                    .font(.callout)
                                    .lineLimit(1)
                                Text(L10n.displayProviderName(state.config.providers[model.provider]?.name ?? model.provider))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.id == state.activeModelID {
                                Text(L10n.t("推理 \(state.config.agent.reasoningEffort.uiTitle)", "Reasoning \(state.config.agent.reasoningEffort.uiTitle)"))
                                    .font(.caption2)
                                    .foregroundStyle(reasoningColor(state.config.agent.reasoningEffort))
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            model.id == state.activeModelID
                                ? HiveTheme.amber.opacity(0.10)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("推理强度", "Reasoning effort"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(state.config.agent.reasoningEffort.uiTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(reasoningColor(state.config.agent.reasoningEffort))
                }
                CometReasoningSlider(effort: reasoningBinding)
            }
        }
        .padding(14)
        .frame(width: 380)
        .background(HiveBackground())
    }

    private var reasoningBinding: Binding<ReasoningEffort> {
        Binding(
            get: { state.config.agent.reasoningEffort },
            set: { newValue in
                state.config.agent.reasoningEffort = newValue
                state.saveConfig()
            }
        )
    }

    private func reasoningColor(_ level: ReasoningEffort) -> Color {
        switch level {
        case .off: return .secondary
        case .low: return .cyan
        case .medium: return HiveTheme.amber
        case .high: return .orange
        case .max: return .pink
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in
                let imported = state.importAttachments(from: panel.urls)
                pendingAttachments.append(contentsOf: imported)
            }
        }
    }

    // MARK: - AI 用量

    private var usageBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "chart.bar.xaxis")
                .foregroundStyle(HiveTheme.amberDeep)
            Text(tr("AI 用量", "AI usage"))
                .fontWeight(.medium)
            Text("\(state.usageStats.totalTokens.formatted()) tok")
                .monospacedDigit()
            if state.usageStats.promptTokens > 0 {
                Text(L10n.t("缓存 \(cachePercent)", "Cache \(cachePercent)"))
                    .monospacedDigit()
            }
            if state.lastRunUsage.totalTokens > 0 {
                Text(L10n.t("本次 \(state.lastRunUsage.totalTokens.formatted())", "This run \(state.lastRunUsage.totalTokens.formatted())"))
                    .foregroundStyle(.tertiary)
            }
            Text(tr("\(state.usageStats.modelCalls) 轮 · \(state.usageStats.runs) 次", "\(state.usageStats.modelCalls) calls · \(state.usageStats.runs) runs"))
                .monospacedDigit()
            Spacer()
            Button {
                showUsage.toggle()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.plain)
            .help(tr("查看 AI 用量明细", "View AI usage details"))
            .popover(isPresented: $showUsage, arrowEdge: .bottom) {
                usagePopover
            }
            Menu {
                Button(tr("查看用量明细", "View usage details")) { showUsage = true }
                Button(tr("复制统计", "Copy stats")) { copyUsage() }
                Divider()
                Button(tr("清零当前会话统计", "Reset current chat stats"), role: .destructive) {
                    state.resetUsageStats()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(tr("AI 用量工具", "AI usage tools"))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .hiveGlass(corner: 0, tint: HiveTheme.amber.opacity(0.015))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(HiveTheme.hairline)
                .frame(height: 1)
        }
    }

    private var cachePercent: String {
        String(format: "%.1f%%", state.usageStats.cacheHitRate * 100)
    }

    private var usagePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("AI 用量", "AI usage"))
                    .font(.headline)
                Spacer()
                Button(L10n.t("清零", "Reset")) {
                    state.resetUsageStats()
                }
                .font(.caption)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                GridRow {
                    Text("Prompt")
                    Text("\(state.usageStats.promptTokens.formatted()) tok")
                        .monospacedDigit()
                }
                GridRow {
                    Text("Completion")
                    Text("\(state.usageStats.completionTokens.formatted()) tok")
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("总计", "Total"))
                    Text("\(state.usageStats.totalTokens.formatted()) tok")
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("缓存命中", "Cache hits"))
                    Text("\(state.usageStats.cachedTokens.formatted()) tok · \(cachePercent)")
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("模型调用", "Model calls"))
                    Text(L10n.t("\(state.usageStats.modelCalls) 轮", "\(state.usageStats.modelCalls) rounds"))
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("运行次数", "Runs"))
                    Text(L10n.t("\(state.usageStats.runs) 次", "\(state.usageStats.runs) runs"))
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("工具调用", "Tool calls"))
                    Text(L10n.t("\(state.usageStats.toolCalls) 次", "\(state.usageStats.toolCalls) calls"))
                        .monospacedDigit()
                }
                GridRow {
                    Text(L10n.t("平均每次", "Avg per run"))
                    Text("\(state.usageStats.averageTokensPerRun.formatted()) tok")
                        .monospacedDigit()
                }
            }
            .font(.caption)

            Divider()

            Text(L10n.t("按当前会话累计;缓存字段来自模型返回的 usage。数据保存在本地 SQLite。", "Accumulated for the current conversation; cache fields come from model usage. Stored locally in SQLite."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 330)
    }

    private func copyUsage() {
        let text = L10n.t("""
        AI 用量(当前会话)
        Prompt: \(state.usageStats.promptTokens)
        Completion: \(state.usageStats.completionTokens)
        Total: \(state.usageStats.totalTokens)
        Cached: \(state.usageStats.cachedTokens)
        缓存命中率: \(cachePercent)
        模型调用: \(state.usageStats.modelCalls)
        运行次数: \(state.usageStats.runs)
        工具调用: \(state.usageStats.toolCalls)
        """, "\n        AI usage (current conversation)\n        Prompt: \(state.usageStats.promptTokens)\n        Completion: \(state.usageStats.completionTokens)\n        Total: \(state.usageStats.totalTokens)\n        Cached: \(state.usageStats.cachedTokens)\n        Cache hit rate: \(cachePercent)\n        Model calls: \(state.usageStats.modelCalls)\n        Runs: \(state.usageStats.runs)\n        Tool calls: \(state.usageStats.toolCalls)\n        ")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var recentArtifacts: [Artifact] {
        var seen = Set<String>()
        var result: [Artifact] = []
        for message in state.messages.reversed() {
            for file in message.fileAttachments.reversed() {
                guard !seen.contains(file.path) else { continue }
                seen.insert(file.path)
                result.append(Artifact(attachment: file))
                if result.count >= 12 { return result }
            }
        }
        return result
    }

    private var artifactMenu: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("产物预览", "Artifact preview"))
                        .font(.headline)
                    Text(L10n.t("当前会话最近交付的文件", "Files recently delivered in this conversation"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("关闭", "Close")) { showArtifactMenu = false }
                    .font(.caption)
            }

            if recentArtifacts.isEmpty {
                Text(L10n.t("当前会话还没有产物文件。", "No artifact files in this conversation yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(recentArtifacts, id: \.url.path) { artifact in
                            Button {
                                showArtifactMenu = false
                                openArtifact(artifact)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: artifact.kind.icon)
                                        .foregroundStyle(HiveTheme.amberDeep)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(artifact.name)
                                            .font(.callout)
                                            .lineLimit(1)
                                        Text(artifact.url.deletingLastPathComponent().path)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }

            Divider()

            Button {
                showArtifactMenu = false
                chooseArtifactFile()
            } label: {
                Label(L10n.t("从本地选择文件…", "Choose a file from this Mac…"), systemImage: "doc.badge.plus")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(HiveTheme.amberDeep)
        }
        .padding(14)
        .frame(width: 330)
    }

    private func chooseArtifactFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                openArtifact(Artifact(url: url))
            }
        }
    }

    private func openArtifact(_ file: FileAttachment) {
        openArtifact(Artifact(attachment: file))
    }

    private func openArtifact(_ artifact: Artifact) {
        switch ArtifactPreferences.mode(for: artifact.kind) {
        case .sidebar:
            withAnimation(.easeInOut(duration: 0.18)) {
                artifactPreview = artifact
            }
        case .window:
            artifactWindow = artifact
        case .external:
            NSWorkspace.shared.open(artifact.url)
        }
    }

    private func send() {
        let text = input
        let attachments = pendingAttachments
        guard !sendDisabled else { return }
        input = ""
        pendingAttachments = []
        Task {
            await state.sendStreaming(text, attachments: attachments)
        }
    }
}

// MARK: - 滚动状态

private struct ScrollBottomObserver: ViewModifier {
    @Binding var scrolledUp: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                let maxOffset = max(0, geometry.contentSize.height - geometry.containerSize.height)
                return maxOffset - geometry.contentOffset.y > 160
            } action: { _, value in
                if scrolledUp != value {
                    scrolledUp = value
                }
            }
        } else {
            content
        }
    }
}

// MARK: - 滚动条

/// 让 SwiftUI 底层 NSScrollView 使用 overlay 滚动条并自动隐藏。
private struct ScrollbarAutohide: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(from: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(from: nsView) }
    }

    private func configure(from view: NSView) {
        var current: NSView? = view.superview
        while let candidate = current {
            if let scrollView = candidate as? NSScrollView {
                scrollView.scrollerStyle = .overlay
                scrollView.autohidesScrollers = true
                scrollView.hasVerticalScroller = true
                scrollView.verticalScroller?.controlSize = .small
                scrollView.verticalScrollElasticity = .automatic
                return
            }
            current = candidate.superview
        }
    }
}

// MARK: - 滚动请求

private struct ScrollRequest: Equatable {
    let messageID: UUID
    let nonce: Int
}

// MARK: - 消息行

struct MessageRow: View {
    let message: ChatMessage
    let assistantName: String
    var onOpenArtifact: ((FileAttachment) -> Void)? = nil

    var body: some View {
        if message.role == .user {
            userRow
        } else if message.role == .assistant {
            assistantRow
        } else {
            systemRow
        }
    }

    private var userRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Spacer(minLength: 64)
            VStack(alignment: .trailing, spacing: 4) {
                bubble(text: visibleText, isUser: true)
                if !message.fileAttachments.isEmpty {
                    attachments
                }
                Text(L10n.t("你", "You"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var visibleText: String {
        let text = message.content.plainText
        guard let range = text.range(of: "\n\n[用户上传附件]") else { return text }
        let body = String(text[..<range.lowerBound])
        return body.isEmpty ? L10n.t("已上传 \(message.fileAttachments.count) 个附件", "Uploaded \(message.fileAttachments.count) attachments") : body
    }

    private var assistantRow: some View {
        HStack(alignment: .top, spacing: 9) {
            HiveMark(size: 25)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(assistantName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("HIVE")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(HiveTheme.amber.opacity(0.14), in: Capsule())
                        .foregroundStyle(HiveTheme.amberDeep)
                }
                if message.content.plainText.isEmpty {
                    Text(L10n.t("正在思考…", "Thinking…"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    bubble(text: message.content.plainText, isUser: false)
                }
                attachments
            }
            Spacer(minLength: 40)
        }
    }

    private var systemRow: some View {
        HStack {
            Image(systemName: "info.circle")
            Text(message.content.plainText)
                .textSelection(.enabled)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .hiveGlass(corner: 10, tint: HiveTheme.amber.opacity(0.025))
    }

    private func bubble(text: String, isUser: Bool) -> some View {
        bubbleContent(text, isUser: isUser)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .hiveGlass(
                corner: 14,
                tint: isUser ? HiveTheme.amber.opacity(0.07) : Color.white.opacity(0.018)
            )
    }

    @ViewBuilder
    private func bubbleContent(_ text: String, isUser: Bool) -> some View {
        if isUser {
            Text(text)
                .font(.system(.body, design: .rounded))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            HiveMarkdownView(text: text)
        }
    }

    @ViewBuilder
    private var attachments: some View {
        if !message.fileAttachments.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(message.fileAttachments) { file in
                    HStack(spacing: 7) {
                        Button {
                            if let onOpenArtifact {
                                onOpenArtifact(file)
                            } else {
                                openFile(file.path)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(HiveTheme.amberDeep)
                                Text(file.name)
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .hiveGlass(corner: 8, tint: HiveTheme.amber.opacity(0.025), interactive: true)
                        }
                        .buttonStyle(.plain)

                        Button {
                            revealInFinder(file.path)
                        } label: {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("在 Finder 中显示", "Reveal in Finder"))
                    }
                }
            }
        }
    }

    private func openFile(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
