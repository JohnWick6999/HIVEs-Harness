import AppKit
import SwiftUI
import HiveHarnessCore

struct ChatView: View {
    @Environment(AppState.self) private var state
    @State private var input = ""
    @State private var pendingAttachments: [FileAttachment] = []
    @State private var showModelPanel = false
    @State private var showSettings = false
    @State private var showMarketplace = false
    @State private var showWorkbench = false
    @State private var showRunHistory = false
    @State private var showBackgroundTasks = false
    @State private var showContext = false
    @State private var showTaskAdd = false
    @State private var taskQuickAddText = ""
    @State private var taskQuickAddRound = 1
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
                                .help("回到最新对话")
                                .padding(.top, showsTaskPill ? 56 : 12)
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
                .overlay(alignment: .topTrailing) {
                    TaskForecastPanel()
                        .padding(.top, 10)
                        .padding(.trailing, 16)
                        .zIndex(20)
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
        }
        .sheet(isPresented: $showMarketplace) {
            MarketplaceView()
                .environment(state)
        }
        .sheet(isPresented: $showWorkbench) {
            WorkbenchView()
                .environment(state)
        }
        .sheet(isPresented: $showRunHistory) {
            RunHistoryView()
                .environment(state)
        }
        .sheet(isPresented: $state.showPluginStudio) {
            PluginStudioView()
                .environment(state)
        }
        .sheet(isPresented: $showBackgroundTasks) {
            AgentBackgroundTasksView()
                .environment(state)
        }
        .sheet(item: $artifactWindow) { artifact in
            ArtifactPreviewPanel(artifact: artifact) { artifactWindow = nil }
                .frame(width: 820, height: 640)
        }
        .tint(HiveTheme.amberDeep)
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

    private var header: some View {
        HStack(spacing: 9) {
            Menu {
                ForEach(state.availablePersonas) { persona in
                    Button {
                        state.selectPersona(persona.id)
                    } label: {
                        if persona.id == state.selectedPersona {
                            Label(persona.meta.name, systemImage: "checkmark")
                        } else {
                            Text(persona.meta.name)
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
                showTaskAdd.toggle()
            } label: {
                HStack(spacing: 4) {
                    // 注意:使用系统确实存在的 SF Symbol(checklist);checklist.badge.plus 在当前系统不存在会渲染空白。
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                    Text("任务")
                        .font(.caption2)
                }
                .foregroundStyle(showsTaskPill ? HiveTheme.amberDeep : Color.secondary)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .hiveGlass(corner: 8, tint: HiveTheme.amber.opacity(showsTaskPill ? 0.08 : 0.02), interactive: true)
            }
            .buttonStyle(.plain)
            .help("添加任务到任务看板")
            .accessibilityLabel("添加任务")
            .popover(isPresented: $showTaskAdd, arrowEdge: .bottom) {
                taskQuickAddPopover
            }

            Button {
                showArtifactMenu.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text("预览")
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
            .help("预览产物")
            .popover(isPresented: $showArtifactMenu, arrowEdge: .bottom) {
                artifactMenu
            }

            if state.isBusy {
                ProgressView()
                    .controlSize(.small)
                Text("思考中…")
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
        state.availablePersonas.first { $0.id == state.selectedPersona }?.meta.name
            ?? state.selectedPersona
    }

    // MARK: - 会话

    private var sessionMenu: some View {
        Menu {
            Button("新建会话") { state.newSession() }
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
            Button("分叉当前会话") { state.forkCurrentSession() }
            Button("撤销上一轮") { state.undoLastTurn() }
            Button("清空当前会话") { state.clearCurrentSession() }
            Button("删除当前会话", role: .destructive) { state.deleteCurrentSession() }
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("会话")
    }

    // MARK: - 工作模式与审批

    private var modeMenu: some View {
        Menu {
            ForEach(WorkMode.allCases, id: \.rawValue) { mode in
                Button {
                    Task { await state.setWorkMode(mode) }
                } label: {
                    if mode == state.config.agent.workMode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Text(mode.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: modeIcon)
                Text(state.config.agent.workMode.title)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(modeColor.opacity(0.12), in: Capsule())
            .foregroundStyle(modeColor)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(state.config.agent.workMode.detail)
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
                Text(request.subject ?? request.kind.title)
                    .font(.caption.weight(.semibold))
                Spacer()
            }
            Text(request.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(8)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button("拒绝") { state.resolveApproval(.reject) }
                    .keyboardShortcut(.cancelAction)
                Button("允许 10 分钟") { state.resolveApproval(.always) }
                    .help("仅对当前工具和同一目标（命令 / host / 路径）生效 10 分钟；切换模式、会话或重启后失效")
                Button("允许一次") { state.resolveApproval(.once) }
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
                .help(state.contextState.isActualUsage ? "上下文用量(模型实际 usage)" : "上下文用量(本地估算)")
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
        case "auto": return "自动捕获"
        case "tool": return "工具写入"
        default: return "手动添加"
        }
    }

    private var contextPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("上下文用量")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text("模型")
                    Text(state.contextState.model.isEmpty ? state.config.llm.model : state.contextState.model)
                }
                GridRow {
                    Text("窗口")
                    Text("\(state.contextState.contextLimit) tokens")
                }
                GridRow {
                    Text("可用预算")
                    Text("\(state.contextState.budget) tokens")
                }
                if let actual = state.contextState.actualPromptTokens, actual > 0 {
                    GridRow {
                        Text("上次请求实际")
                        Text("\(actual) prompt + \(state.contextState.actualCompletionTokens ?? 0) output")
                            .monospacedDigit()
                    }
                }
                GridRow {
                    Text("本地估算")
                    Text("\(state.contextState.estimatedTokens) tokens")
                        .monospacedDigit()
                }
                GridRow {
                    Text("显示占用")
                    Text("\(state.contextState.displayTokens.formatted()) / \(state.contextState.contextLimit.formatted()) · \(contextPercentText)")
                        .monospacedDigit()
                }
                GridRow {
                    Text("摘要覆盖")
                    Text("\(state.contextState.coveredCount) 条消息")
                }
            }
            .font(.caption)

            Text(state.contextState.isActualUsage
                 ? "圆环优先使用模型返回的真实 prompt token;本地估算仅作兜底。"
                 : "当前模型未返回 usage,圆环使用本地估算;下一条消息后会自动校准。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if state.contextState.prunedTools > 0 {
                Text("本轮节选 \(state.contextState.prunedTools) 条超长工具结果")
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
                                        Text(section.title)
                                            .font(.caption)
                                        if section.count > 0 {
                                            Text("\(section.count)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if !section.detail.isEmpty {
                                        Text(section.detail)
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
                    Text("记忆注入来源")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(receipts) { receipt in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(receipt.contentPreview)
                                .font(.caption2)
                                .lineLimit(2)
                            HStack(spacing: 6) {
                                Text(memorySourceLabel(receipt.sourceKind))
                                Text("置信 \(Int(receipt.confidence * 100))%")
                                if let score = receipt.score {
                                    Text(String(format: "分 %.2f", score))
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        }
                    }
                }
                Text("最近一次请求的模型可见上下文账单;本地估算,用于解释模型为何看到这些内容。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            if state.contextState.hasCompaction {
                Text("压缩摘要")
                    .font(.caption.weight(.semibold))
                ScrollView {
                    Text(state.contextState.summary)
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 170)
                Text("原始消息仍完整保存在会话历史中;关闭提示后不会丢失。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("尚未触发压缩。达到可用预算的 85% 时,会保留最近两轮并自动生成交接摘要。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 380)
    }

    // MARK: - 任务快速添加 (UX-1)

    private var taskQuickAddPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("添加任务")
                .font(.caption.weight(.semibold))
            TextField("任务内容", text: $taskQuickAddText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 270)
                .onSubmit { submitTaskQuickAdd() }
            HStack(spacing: 8) {
                Picker("预计轮次", selection: $taskQuickAddRound) {
                    Text("本轮").tag(1)
                    Text("下一轮").tag(2)
                    Text("后续").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
                Spacer()
                Button("添加") { submitTaskQuickAdd() }
                    .disabled(taskQuickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("添加后任务面板以右上角小胶囊出现;点击胶囊可展开编辑。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 300)
    }

    private func submitTaskQuickAdd() {
        let trimmed = taskQuickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.addTaskPlanItem(content: trimmed, round: taskQuickAddRound)
        taskQuickAddText = ""
        taskQuickAddRound = 1
        showTaskAdd = false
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
                Text("把任务交给 HIVE")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("描述目标,HIVE 会判断是否需要工具、计划或向你提问。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { _, item in
                    Button {
                        input = item.prompt
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Image(systemName: item.icon)
                                    .foregroundStyle(HiveTheme.amberDeep)
                                Text(item.title)
                                    .font(.callout.weight(.semibold))
                            }
                            Text(item.prompt)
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
            Text("没有配置 API Key 时,HIVE's Harness 会以本地回退模式回复")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private static let suggestions: [(icon: String, title: String, prompt: String)] = [
        ("chevron.left.forwardslash.chevron.right", "审查代码", "审查当前工作区的代码,指出风险并给出可执行的修复建议。"),
        ("map", "规划项目", "帮我把这个目标拆成可执行的里程碑、任务和风险清单。"),
        ("magnifyingglass", "调研主题", "调研这个主题,优先一手来源,给出结论、证据和未知项。"),
        ("text.quote", "整理材料", "把下面的材料整理成结构清晰的简报,保留关键事实。"),
    ]

    private var toolTraceRow: some View {
        let summary = ToolTraceSummary.grouped(state.lastToolTrace)
        return HStack(spacing: 6) {
            Image(systemName: "wrench.and.screwdriver")
                .foregroundStyle(HiveTheme.amberDeep)
            Text("调用了 \(summary.count) 个工具")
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
                    TextField("交给 HIVE 一个任务…", text: $input, axis: .vertical)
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
                    .help("上传文件(最多 12 个,单个 30MB)")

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
                Text("Enter 发送 · Shift+Enter 换行")
                Spacer()
                Text("\(input.count) 字")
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
        .help("发送 (Enter)")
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
                Text(state.config.agent.reasoningEffort.title)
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
        .help("模型与推理强度")
        .popover(isPresented: $showModelPanel, arrowEdge: .bottom) {
            modelPanel
        }
    }

    private var modelPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("模型与推理")
                        .font(.headline)
                    Text("所有可用模型 · 选择即设为首选")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { showModelPanel = false }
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
                                Text(model.name)
                                    .font(.callout)
                                    .lineLimit(1)
                                Text(state.config.providers[model.provider]?.name ?? model.provider)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.id == state.activeModelID {
                                Text("推理 \(state.config.agent.reasoningEffort.title)")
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
                    Text("推理强度")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(state.config.agent.reasoningEffort.title)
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
            Text("AI 用量")
                .fontWeight(.medium)
            Text("\(state.usageStats.totalTokens.formatted()) tok")
                .monospacedDigit()
            if state.usageStats.promptTokens > 0 {
                Text("缓存 \(cachePercent)")
                    .monospacedDigit()
            }
            if state.lastRunUsage.totalTokens > 0 {
                Text("本次 \(state.lastRunUsage.totalTokens.formatted())")
                    .foregroundStyle(.tertiary)
            }
            Text("\(state.usageStats.modelCalls) 轮 · \(state.usageStats.runs) 次")
                .monospacedDigit()
            Spacer()
            Button {
                showUsage.toggle()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.plain)
            .help("查看 AI 用量明细")
            .popover(isPresented: $showUsage, arrowEdge: .bottom) {
                usagePopover
            }
            Menu {
                Button("查看用量明细") { showUsage = true }
                Button("复制统计") { copyUsage() }
                Divider()
                Button("清零当前会话统计", role: .destructive) {
                    state.resetUsageStats()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("AI 用量工具")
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
                Text("AI 用量")
                    .font(.headline)
                Spacer()
                Button("清零") {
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
                    Text("总计")
                    Text("\(state.usageStats.totalTokens.formatted()) tok")
                        .monospacedDigit()
                }
                GridRow {
                    Text("缓存命中")
                    Text("\(state.usageStats.cachedTokens.formatted()) tok · \(cachePercent)")
                        .monospacedDigit()
                }
                GridRow {
                    Text("模型调用")
                    Text("\(state.usageStats.modelCalls) 轮")
                        .monospacedDigit()
                }
                GridRow {
                    Text("运行次数")
                    Text("\(state.usageStats.runs) 次")
                        .monospacedDigit()
                }
                GridRow {
                    Text("工具调用")
                    Text("\(state.usageStats.toolCalls) 次")
                        .monospacedDigit()
                }
                GridRow {
                    Text("平均每次")
                    Text("\(state.usageStats.averageTokensPerRun.formatted()) tok")
                        .monospacedDigit()
                }
            }
            .font(.caption)

            Divider()

            Text("按当前会话累计;缓存字段来自模型返回的 usage。数据保存在本地 SQLite。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 330)
    }

    private func copyUsage() {
        let text = """
        AI 用量(当前会话)
        Prompt: \(state.usageStats.promptTokens)
        Completion: \(state.usageStats.completionTokens)
        Total: \(state.usageStats.totalTokens)
        Cached: \(state.usageStats.cachedTokens)
        缓存命中率: \(cachePercent)
        模型调用: \(state.usageStats.modelCalls)
        运行次数: \(state.usageStats.runs)
        工具调用: \(state.usageStats.toolCalls)
        """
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
                    Text("产物预览")
                        .font(.headline)
                    Text("当前会话最近交付的文件")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") { showArtifactMenu = false }
                    .font(.caption)
            }

            if recentArtifacts.isEmpty {
                Text("当前会话还没有产物文件。")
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
                Label("从本地选择文件…", systemImage: "doc.badge.plus")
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
                Text("你")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var visibleText: String {
        let text = message.content.plainText
        guard let range = text.range(of: "\n\n[用户上传附件]") else { return text }
        let body = String(text[..<range.lowerBound])
        return body.isEmpty ? "已上传 \(message.fileAttachments.count) 个附件" : body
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
                    Text("正在思考…")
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
                        .help("在 Finder 中显示")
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
