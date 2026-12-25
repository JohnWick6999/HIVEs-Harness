import Foundation
import HiveHarnessCore

// App-side display mappings for values whose Chinese defaults live in
// HiveHarnessCore. Core data and tests stay untouched; the UI picks the
// language at render time so switching languages updates immediately.

extension WorkMode {
    var uiTitle: String {
        switch self {
        case .chat: return L10n.t("对话", "Chat")
        case .sandbox: return L10n.t("安全", "Safe")
        case .full: return L10n.t("完全控制", "Full control")
        }
    }

    var uiDetail: String {
        switch self {
        case .chat:
            return L10n.t(
                "只读:可列目录、读取任意本地路径,禁止写文件与执行外部代码。",
                "Read-only: you can list directories and read any local path, but writing files and executing external code are disabled."
            )
        case .sandbox:
            return L10n.t(
                "安全:可读任意本地路径,只能写工作区;可在 Seatbelt 沙箱中运行白名单测试/构建命令(run_command),网络默认关闭;禁止 shell/MCP/未隔离的外部执行。",
                "Safe: you can read any local path and write only inside the workspace; allowlisted test/build commands (run_command) may run in the Seatbelt sandbox with network off by default; shell/MCP/unsandboxed external execution are disabled."
            )
        case .full:
            return L10n.t(
                "完全控制:可写工作区外文件、执行本机 Agent,外部写入与执行会请求审批。",
                "Full control: you can write files outside the workspace and run local Agents; external writes and execution ask for approval."
            )
        }
    }
}

extension ApprovalKind {
    var uiTitle: String {
        switch self {
        case .externalWrite: return L10n.t("写入工作区外文件", "Write files outside the workspace")
        case .toolExecution: return L10n.t("执行外部工具", "Run external tool")
        case .auxiliaryModel: return L10n.t("调用辅助模型", "Call auxiliary model")
        case .shell: return L10n.t("执行 Shell 命令", "Run shell command")
        }
    }
}

extension ReasoningEffort {
    var uiTitle: String {
        switch self {
        case .off: return L10n.t("关闭", "Off")
        case .low: return L10n.t("低", "Low")
        case .medium: return L10n.t("中", "Medium")
        case .high: return L10n.t("高", "High")
        case .max: return L10n.t("极高", "Max")
        }
    }
}

extension ClarificationMode {
    var uiTitle: String {
        switch self {
        case .off: return L10n.t("关闭", "Off")
        case .balanced: return L10n.t("平衡", "Balanced")
        case .eager: return L10n.t("积极", "Eager")
        }
    }

    var uiDetail: String {
        switch self {
        case .off:
            return L10n.t(
                "不主动提问;遇到歧义时自行选择可逆的默认方案。",
                "Never asks proactively; when something is ambiguous, picks a reversible default on its own."
            )
        case .balanced:
            return L10n.t(
                "只在关键歧义处提问,每轮最多 2 个;先尝试推断。",
                "Asks only at key ambiguities, at most 2 per round, after first trying to infer the answer."
            )
        case .eager:
            return L10n.t(
                "更主动确认方向,每轮最多 4 个;仍会先尝试从上下文推断。",
                "Confirms direction more proactively, up to 4 questions per round, while still inferring from context first."
            )
        }
    }
}

extension AgentBackgroundTaskStatus {
    var uiTitle: String {
        switch self {
        case .queued: return L10n.t("排队中", "Queued")
        case .running: return L10n.t("运行中", "Running")
        case .completed: return L10n.t("已完成", "Completed")
        case .failed: return L10n.t("失败", "Failed")
        case .cancelled: return L10n.t("已取消", "Cancelled")
        case .interrupted: return L10n.t("已中断", "Interrupted")
        }
    }
}

extension ProviderAPIFormat {
    var uiDetail: String {
        switch self {
        case .chatCompletions: return L10n.t("OpenAI 兼容 /chat/completions（默认）", "OpenAI-compatible /chat/completions (default)")
        case .responses: return L10n.t("OpenAI Responses 格式 /responses", "OpenAI Responses format /responses")
        case .anthropicMessages: return L10n.t("Anthropic Messages 格式", "Anthropic Messages format")
        }
    }
}

extension MarketplaceSource {
    var uiTitle: String {
        switch self {
        case .builtin: return L10n.t("内置", "Built-in")
        case .github: return "GitHub"
        case .modelScope: return L10n.t("魔搭", "ModelScope")
        case .gitLab: return "GitLab"
        case .gitee: return "Gitee"
        case .npm: return "npm"
        case .web: return L10n.t("直链", "Direct link")
        }
    }
}

extension MarketplaceKind {
    var uiTitle: String {
        switch self {
        case .skill: return L10n.t("技能", "Skill")
        case .mcp: return "MCP"
        case .plugin: return L10n.t("插件包", "Plugin bundle")
        }
    }
}

extension PluginTemplate {
    var uiTitle: String {
        switch self {
        case .skillPack: return L10n.t("技能包", "Skill pack")
        case .mcpBridge: return L10n.t("MCP 连接器", "MCP connector")
        case .hybrid: return L10n.t("技能 + MCP", "Skill + MCP")
        }
    }

    var uiDetail: String {
        switch self {
        case .skillPack:
            return L10n.t("一个或多个 SKILL.md,适合可复用的工作流程。", "One or more SKILL.md files for reusable workflows.")
        case .mcpBridge:
            return L10n.t("声明 MCP 服务器,默认停用,审查后启用。", "Declares MCP servers that stay disabled until reviewed and enabled.")
        case .hybrid:
            return L10n.t("技能 + MCP 的组合插件。", "A combined skill + MCP plugin.")
        }
    }
}

extension L10n {
    static func roundTitle(_ round: Int?) -> String {
        let value = round ?? 1
        switch value {
        case 1: return t("本轮", "This round")
        case 2: return t("下一轮", "Next round")
        case 3: return t("再下一轮", "Round after next")
        default: return t("第 \(value) 轮", "Round \(value)")
        }
    }

    /// Maps the Core's default provider/group/model display names without
    /// touching the stored configuration.
    static func displayProviderName(_ raw: String) -> String {
        switch raw {
        case "默认提供商": return t("默认提供商", "Default provider")
        case "Ollama 本地": return t("Ollama 本地", "Local Ollama")
        case "本地回退": return t("本地回退", "Local fallback")
        default:
            if raw.hasPrefix("提供商 "), let n = Int(raw.dropFirst(4)) {
                return t(raw, "Provider \(n)")
            }
            return raw
        }
    }

    static func displayModelGroupName(_ raw: String) -> String {
        switch raw {
        case "默认模型组": return t("默认模型组", "Default model group")
        default: return raw
        }
    }

    static func displayModelName(_ raw: String) -> String {
        var result = raw
        if result.contains("（本地）") {
            result = result.replacingOccurrences(of: "（本地）", with: t("（本地）", " (local)"))
        }
        if result.hasPrefix("本地 · ") {
            result = t("本地 · ", "Local · ") + result.dropFirst(5)
        }
        if result.hasPrefix("模型 "), let n = Int(result.dropFirst(3)) {
            result = t(result, "Model \(n)")
        }
        return result
    }

    static func automationTriggerSummary(_ raw: String) -> String {
        if raw.hasPrefix("文件变更 ") {
            return t(raw, "File change " + String(raw.dropFirst(5)))
        }
        return raw
    }

    static func runEventTitle(_ raw: String) -> String {
        if raw.hasPrefix("上下文 ") {
            return t(raw, "Context " + String(raw.dropFirst(4)))
        }
        switch raw {
        case "开始": return t(raw, "Started")
        case "完成": return t(raw, "Finished")
        case "失败": return t(raw, "Failed")
        case "本地回退": return t(raw, "Local fallback")
        case "成本预算": return t(raw, "Cost budget")
        case "成本预算暂停": return t(raw, "Paused by cost budget")
        case "成本降级切换": return t(raw, "Cost fallback switch")
        case "降级模型继续": return t(raw, "Fallback model continued")
        case "模型成本": return t(raw, "Model cost")
        case "任务计划": return t(raw, "Task plan")
        case "轮次上限": return t(raw, "Round limit")
        case "自动诊断": return t(raw, "Auto diagnostics")
        case "自动诊断(有错误)": return t(raw, "Auto diagnostics (errors)")
        case "hooks 配置无效": return t(raw, "Invalid hooks configuration")
        case "等待用户回答": return t(raw, "Waiting for user answer")
        case "用户回答": return t(raw, "User answer")
        case "运行中断": return t(raw, "Run interrupted")
        default: return raw
        }
    }

    static func contextSectionTitle(id: String, raw: String) -> String {
        switch id {
        case "system": return t(raw, "System prompt")
        case "rules": return t(raw, "Project rules")
        case "repoMap": return t(raw, "Repo map")
        case "memory": return t(raw, "Long-term memory")
        case "skills": return t(raw, "Skill index")
        case "plan": return t(raw, "Forecast task panel")
        case "summary": return t(raw, "Compaction summary")
        case "history": return t(raw, "Conversation history")
        case "toolResults": return t(raw, "Tool results")
        case "toolSpecs": return t(raw, "Tool definitions")
        case "overhead": return t(raw, "Fixed message/tool overhead")
        default: return raw
        }
    }

    static func contextSectionDetail(_ raw: String) -> String {
        switch raw {
        case "人格、工作模式与工具规则": return t(raw, "Persona, work mode, and tool rules")
        case "最近消息与可见任务状态": return t(raw, "Recent messages and visible task state")
        case "工具返回": return t(raw, "Tool output")
        case "消息封装与工具调用固定估算": return t(raw, "Fixed estimate for message framing and tool calls")
        default: return raw
        }
    }
}

extension L10n {
    /// Shared display names/descriptions for bundled personas, skills, and the
    /// built-in marketplace catalog. User-authored content is never touched.
    private static let builtinEnglish: [String: String] = [
        // Built-in personas
        "数据分析师": "Data analyst",
        "数据口径、指标与结论": "Metrics, definitions, and conclusions",
        "通用助手:理解目标、给出可执行方案": "General assistant: understand goals and produce actionable plans",
        "工程师": "Engineer",
        "软件工程:实现、调试、审查与验证": "Software engineering: build, debug, review, and verify",
        "项目规划师": "Project planner",
        "目标拆解、里程碑与风险": "Goal breakdown, milestones, and risks",
        "研究员": "Researcher",
        "技术调研与证据分析": "Technical research and evidence analysis",
        "学习导师": "Learning tutor",
        "分步讲解与理解检查": "Step-by-step explanations and comprehension checks",
        "写作助手": "Writing assistant",
        "结构、语气与编辑": "Structure, tone, and editing",
        // Built-in skills (Skills settings)
        "代码审查": "Code review",
        "逐文件审查 bug、安全、并发与可维护性,按严重级别输出可执行修复建议。": "Review code file by file for bugs, security, concurrency, and maintainability, and report actionable fixes by severity.",
        "会议纪要": "Meeting notes",
        "把零散记录整理成决策、待办、负责人、截止时间与风险。": "Turn scattered notes into decisions, action items, owners, deadlines, and risks.",
        "提交信息生成": "Commit message generator",
        "读取 git diff,生成符合 Conventional Commits 的中文提交信息与变更摘要。": "Read git diff and generate a Conventional Commits commit message and change summary (in Chinese).",
        "调研简报": "Research brief",
        "多源检索、交叉验证、区分事实与推测,输出带引用的技术简报。": "Search multiple sources, cross-validate, separate fact from speculation, and output a cited technical brief.",
        "数据清洗": "Data cleanup",
        "检查 CSV/JSON 数据质量,给出可复现的清洗步骤与校验规则。": "Check CSV/JSON data quality and provide reproducible cleaning steps and validation rules.",
        // Built-in marketplace catalog summaries (shorter wording than Skills.json)
        "逐文件审查 bug、安全、并发与可维护性,按严重级别输出修复建议。": "Review code file by file for bugs, security, concurrency, and maintainability; report actionable fixes by severity.",
        "读取变更,生成符合 Conventional Commits 的中文提交信息。": "Read changes and generate a Conventional Commits message.",
        "Anthropic 官方插件市场目录,可按 `.claude-plugin/marketplace.json` 格式解析与导入。": "Anthropic's official plugin marketplace catalog, parsed and imported in `.claude-plugin/marketplace.json` format.",
        "官方 MCP 服务器参考集合;可在完全控制模式下接入 stdio / HTTP 服务器。": "Official MCP server reference collection; connect stdio / HTTP servers in Full control mode.",
        "你是严格的代码审查者。按以下流程执行:\n1. 先确认审查范围(文件/目录/diff),用 list_dir、read_file 实际读取,不要凭猜测。\n2. 逐文件检查:正确性、边界条件、错误处理、并发/竞态、资源泄漏、注入与路径穿越、密钥泄漏、可维护性。\n3. 每个问题给出:严重级别(阻断/高/中/低)、文件与行号、为什么是问题、最小修复建议。\n4. 区分「确定问题」与「需要验证的疑点」,不要把风格偏好当成 bug。\n5. 最后给出按优先级排序的修复清单;没有发现问题时明确说明审查范围与未覆盖部分。": "You are a strict code reviewer. Follow this process:\n1. Confirm the review scope (files/directories/diff) and read the actual code with list_dir and read_file; do not guess.\n2. Check each file for correctness, boundary conditions, error handling, concurrency/races, resource leaks, injection and path traversal, key leakage, and maintainability.\n3. For each issue give: severity (blocker/high/medium/low), file and line number, why it is a problem, and the minimal fix.\n4. Distinguish “confirmed issues” from “needs verification”; do not treat style preferences as bugs.\n5. Finish with a prioritized fix list; if nothing is found, state clearly what was reviewed and what was not covered.",
        "你是会议纪要整理者。输出结构:\n## 结论与决策\n- 已确定的事项(附依据)\n## 待办\n| 事项 | 负责人 | 截止时间 | 状态 |\n## 未决问题\n## 风险与依赖\n要求:只写记录中真实出现的信息;缺失的负责人/时间标注「未指定」,不要编造;把讨论与决策分开。": "You are a meeting-notes organizer. Output structure:\n## Conclusions and decisions\n- Decided items (with rationale)\n## Action items\n| Item | Owner | Due | Status |\n## Open questions\n## Risks and dependencies\nRequirements: write only information that actually appears in the notes; mark missing owners/dates as “Unspecified” and do not invent them; separate discussion from decisions.",
        "你是提交信息生成器。流程:\n1. 用工作台或 read_file 查看变更;必要时让用户提供 git diff。\n2. 归纳变更类型(feat/fix/refactor/docs/test/chore)与影响范围。\n3. 输出:第一行 `type(scope): 中文摘要`(不超过 72 字符);空行;3-6 条要点,说明动机、行为变化、验证方式。\n4. 不要声称运行过未实际运行的测试;不要编造文件。\n5. 若变更混杂多个主题,建议拆分提交并给出拆分方案。": "You are a commit-message generator. Process:\n1. Inspect changes with the Workbench or read_file; ask the user for git diff if needed.\n2. Determine the change type (feat/fix/refactor/docs/test/chore) and scope of impact.\n3. Output: first line `type(scope): summary` (≤ 72 characters); blank line; 3-6 bullet points covering motivation, behavior changes, and verification.\n4. Do not claim to have run tests that were not actually run; do not invent files.\n5. If the changes mix several topics, suggest splitting the commit and outline how.",
        "你是技术调研员。流程:\n1. 明确问题边界与需要验证的关键假设。\n2. 优先一手来源(源码、官方文档、规范),其次高质量二手来源;记录 URL 与访问时间。\n3. 对冲突信息并列呈现,标注证据强度;区分事实、推断、未验证。\n4. 输出:结论摘要 / 关键证据(带链接)/ 方案对比 / 风险与未知 / 建议下一步。\n5. 不把营销文案当结论,不引用无法打开的链接。": "You are a technical researcher. Process:\n1. Clarify the question boundary and the key hypotheses to verify.\n2. Prefer primary sources (source code, official docs, specifications), then high-quality secondary sources; record URLs and access times.\n3. Present conflicting information side by side and mark evidence strength; separate fact, inference, and unverified claims.\n4. Output: conclusion summary / key evidence (with links) / option comparison / risks and unknowns / suggested next steps.\n5. Do not treat marketing copy as conclusions, and do not cite links that cannot be opened.",
        "你是数据清洗助手。流程:\n1. 读取样本(前 N 行/字段),确认编码、分隔符、字段类型、缺失与重复。\n2. 列出问题:空值、异常值、格式不一致、重复键、时间/金额解析风险。\n3. 给出清洗方案与可复现命令/脚本;优先保留原始文件,输出到新文件。\n4. 给出清洗后的校验:行数、唯一键、空值率、范围检查。\n5. 不确定的语义(如金额单位、时区)先问用户,不要静默猜测。": "You are a data-cleaning assistant. Process:\n1. Read a sample (first N rows/fields) and confirm encoding, delimiters, field types, missing values, and duplicates.\n2. List issues: nulls, outliers, inconsistent formats, duplicate keys, and date/amount parsing risks.\n3. Give a cleaning plan plus reproducible commands/scripts; prefer keeping the original file and writing to a new file.\n4. Provide post-cleaning checks: row count, unique keys, null rate, and range checks.\n5. Ask the user about ambiguous semantics (e.g. currency units, time zones) instead of guessing silently.",
    ]

    static func builtinDisplayText(_ raw: String) -> String {
        guard current == "en" else { return raw }
        return builtinEnglish[raw] ?? raw
    }

    /// Localizes the known labels inside Core-built approval detail text while
    /// leaving commands, paths, and other data untouched.
    static func approvalDetail(_ raw: String) -> String {
        guard current == "en" else { return raw }
        var text = raw
        let replacements: [(String, String)] = [
            ("创建/切换分支: ", "Create/switch branch: "),
            ("暂存全部变更 (git add -A)", "Stage all changes (git add -A)"),
            ("暂存: ", "Stage: "),
            ("提交变更:\n", "Commit changes:\n"),
            ("推送分支到远端(非强制):\n", "Push branch to remote (non-force):\n"),
            ("创建 Pull Request:\n", "Create pull request:\n"),
            ("创建 worktree 分支 ", "Create worktree branch "),
            ("原因: ", "Reason: "),
            ("策略: ", "Policy: "),
            ("[browser policy] 浏览器动作逐次审批,不复用租约;仅允许 .hive/browser.json allowlist 内的公网地址,所有导航/重定向/子请求经 CDP Fetch 拦截。", "[browser policy] Browser actions are approved each time without reusing leases; only public addresses inside the .hive/browser.json allowlist are allowed, and all navigations/redirects/subrequests are intercepted via CDP Fetch."),
            ("[taint guard] 本轮已读取不可信网页/搜索内容;为防止提示注入驱动数据外发,本次联网需要重新审批,不复用之前租约。", "[taint guard] Untrusted web/search content was read in this turn; to prevent prompt-injection-driven data exfiltration, this network action requires fresh approval without reusing the previous lease."),
        ]
        for (zh, en) in replacements {
            text = text.replacingOccurrences(of: zh, with: en)
        }
        return text
    }
}

extension L10n {
    /// Locale used for date/number display in the UI.
    static var displayLocale: Locale {
        Locale(identifier: current == "zh" ? "zh_CN" : "en_US")
    }
}

extension Date {
    /// Locale-aware replacement for `formatted(date:time:)` so English mode
    /// never shows Chinese date text on a Chinese macOS.
    func hiveFormatted(
        date: Date.FormatStyle.DateStyle = .abbreviated,
        time: Date.FormatStyle.TimeStyle = .shortened
    ) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: L10n.displayLocale))
    }
}

extension L10n {
    /// Best-effort English rendering of the static labels that Core embeds in
    /// run event details (cost budget notes, round counters). Commands, paths,
    /// model output and other data pass through unchanged.
    static func runEventDetail(_ raw: String) -> String {
        guard current == "en" else { return raw }
        if raw.hasPrefix("第 "), raw.hasSuffix(" 轮") {
            let digits = raw.dropFirst(2).dropLast(2)
            if !digits.isEmpty, digits.allSatisfy(\.isNumber) {
                return "Round \(digits)"
            }
        }
        var text = approvalDetail(raw)
        let replacements: [(String, String)] = [
            ("· 本轮约 $", "· this turn ≈ $"),
            ("· 累计约 $", "· total ≈ $"),
            ("已达到本轮成本预算(累计约 ", "This turn's cost budget was reached (total ≈ "),
            (" / 预算 ", " / budget "),
            (");已自动切换降级模型 ", "); automatically switched to fallback model "),
            ("(原模型 ", " (original model "),
            (")继续完成任务。", ") to continue the task."),
            ("降级模型 ", "Fallback model "),
            (" 继续执行;累计约 ", " continues; total ≈ "),
            ("(原预算 ", " (original budget "),
            ("),已暂停后续模型调用;本轮请求的 ", "), paused further model calls; the "),
            (" 个工具调用尚未执行。可在 设置→成本 调整预算或切换周期后重试。", " tool calls requested in this turn were not executed. Adjust the budget or switch the period in Settings → Cost, then retry."),
            (" 已配置 switch 但未设置 fallback_model_id,已暂停。", " switch is configured but fallback_model_id is not set; paused."),
            (" 已配置 switch 但找不到可用降级模型 ", " switch is configured but no usable fallback model was found: "),
            (",已暂停。", "; paused."),
            ("本轮剩余预算 $", "Remaining budget this turn $"),
            ("预算保护已启用但未设上限;本轮成本将记账", "Budget protection is enabled with no limit; this turn's cost will be recorded."),
            ("当前没有任务计划。(revision=", "No task plan yet. (revision="),
            ("诊断: ", "Diagnostics: "),
            (" 文件 · ", " files · "),
            ("未发现诊断问题。", "No diagnostic issues found."),
        ]
        for (zh, en) in replacements {
            text = text.replacingOccurrences(of: zh, with: en)
        }
        return text
    }
}

extension L10n {
    /// Display-layer English rendering for Core-generated error messages that
    /// are surfaced to the user. Unknown messages pass through unchanged.
    static func coreMessage(_ raw: String) -> String {
        guard current == "en" else { return raw }
        var text = raw
        let replacements: [(String, String)] = [
            // Ollama discovery
            ("Ollama 地址无效: ", "Invalid Ollama address: "),
            ("无法连接本机 Ollama(", "Cannot reach local Ollama ("),
            ("。请确认 Ollama 已启动(local-model status / launchctl list | grep ollama)。", "). Make sure Ollama is running (local-model status / launchctl list | grep ollama)."),
            ("Ollama 返回 HTTP ", "Ollama returned HTTP "),
            ("Ollama 响应解析失败: ", "Failed to parse Ollama response: "),
            ("缺少 models 数组", "Missing models array"),
            // Git workflow / workspace
            ("当前工作区不是 Git 仓库;请先初始化 Git 或切到 Git 仓库。", "This workspace is not a Git repository; initialize Git or switch to a Git repository first."),
            ("Git 操作失败: ", "Git operation failed: "),
            ("找不到可用的 GitHub CLI(gh): ", "GitHub CLI (gh) not found: "),
            ("。请安装 gh 并登录(gh auth login),或先仅做本地 branch/commit。", ". Install gh and sign in (gh auth login), or do only local branch/commit for now."),
            ("命令失败(exit ", "Command failed (exit "),
            ("已暂存全部变更", "Staged all changes"),
            ("已暂存: ", "Staged: "),
            ("已切换分支: ", "Switched to branch: "),
            ("已创建并切换分支: ", "Created and switched to branch: "),
            ("已创建 worktree: ", "Created worktree: "),
            ("（工作区没有未提交的文本 diff;未跟踪文件见 git status）", "(No uncommitted text diff in the workspace; see git status for untracked files)"),
            ("（不是 Git 仓库）", "(Not a Git repository)"),
            ("commit message 不能为空", "Commit message cannot be empty"),
            ("commit message 过长(最多 4000 字符)", "Commit message is too long (max 4000 characters)"),
            ("未找到 git remote「", "Git remote not found: “"),
            ("」;请先配置远端。", "”; configure a remote first."),
            ("PR title 不能为空且不超过 500 字符", "PR title is required and must be at most 500 characters"),
            ("PR body 过长(最多 30000 字符)", "PR body is too long (max 30000 characters)"),
            ("PR base 与 head 不能相同", "PR base and head must differ"),
            ("worktree 路径已存在: ", "Worktree path already exists: "),
            ("路径不在工作区: ", "Path is outside the workspace: "),
            ("文件或目录不存在: ", "File or directory not found: "),
            ("这是目录,不是文件: ", "This is a directory, not a file: "),
            ("文件过大,无法预览: ", "File is too large to preview: "),
            ("当前平台不支持本机命令执行", "Local command execution is not supported on this platform"),
            ("空命令", "Empty command"),
            // Marketplace
            ("无法识别的链接: ", "Unrecognized link: "),
            ("暂不支持的市场来源: ", "Unsupported marketplace source: "),
            ("请求失败(HTTP ", "Request failed (HTTP "),
            ("GitHub 限流: ", "GitHub rate limit: "),
            ("请在插件市场右上角设置 GitHub Token(未认证仅 60 次/时)。", " Set a GitHub token at the top right of the plugin marketplace (60 requests/hour unauthenticated)."),
            ("没有找到可安装的 SKILL.md", "No installable SKILL.md found"),
            ("插件包无效: ", "Invalid plugin package: "),
            // Teams
            ("团队需要 Git 工作区: ", "Teams require a Git workspace: "),
            ("团队参数无效: ", "Invalid team argument: "),
            ("找不到团队会话: ", "Team session not found: "),
            ("至少需要一个团队任务", "At least one team task is required"),
            ("最多 8 个团队任务", "At most 8 team tasks"),
            // Local account
            ("请填写显示名(例如 Beta Tester)", "Enter a display name (e.g. Beta Tester)"),
            ("尚未创建本地账号", "No local account has been created yet"),
            ("本地账号文件无法读取: ", "Cannot read the local account file: "),
            // Skills
            ("技能包无效: ", "Invalid skill package: "),
            ("技能未安装: ", "Skill is not installed: "),
            ("技能源必须是目录", "Skill source must be a directory"),
            ("缺少 SKILL.md", "Missing SKILL.md"),
            ("安装后无法解析技能 ", "Unable to parse skill after install: "),
            // Personas
            ("内置人格不可删除;可恢复默认: ", "Built-in personas cannot be deleted; restore the default instead: "),
            ("人格不存在: ", "Persona not found: "),
            ("当前人格目录不可写", "The persona directory is not writable"),
            // Supply chain
            ("供应链目录不存在: ", "Supply-chain directory not found: "),
            ("不支持的供应链类型: ", "Unsupported supply-chain type: "),
            ("目录文件过多(", "Too many files in directory ("),
            ("供应链签名密钥不可用: ", "Supply-chain signing key unavailable: "),
            ("签名无效: ", "Invalid signature: "),
            ("隔离记录不存在: ", "Quarantine record not found: "),
            ("原路径已存在,拒绝覆盖: ", "Original path already exists; refusing to overwrite: "),
            ("供应链清单无效: ", "Invalid supply-chain manifest: "),
            // MCP
            ("MCP HTTP 端点无效: ", "Invalid MCP HTTP endpoint: "),
            ("无法启动 MCP 服务器 ", "Unable to start MCP server "),
            ("MCP 工具执行失败: ", "MCP tool execution failed: "),
            // Automations
            ("Automations 配置无效: ", "Invalid automations configuration: "),
            ("无法读取 .hive/automations.json: ", "Unable to read .hive/automations.json: "),
            ("JSON 解析失败: ", "JSON parse failed: "),
            ("仅支持 version=1", "Only version=1 is supported"),
            ("automations 最多 16 条", "At most 16 automations"),
            ("automation id 无效或重复: ", "Invalid or duplicate automation id: "),
            // Task plan
            ("任务列表最多 50 项,当前 ", "At most 50 tasks; currently "),
            (" 项", " items"),
            ("任务内容不能为空", "Task content cannot be empty"),
            ("同一时间只能有一个正在执行的任务", "Only one task can be in progress at a time"),
            ("缺少 todos 参数,且必须是数组", "Missing todos parameter; it must be an array"),
            ("任务项格式无效", "Invalid task item format"),
            ("任务内容过长(", "Task content is too long ("),
            (" 字,上限 1000)", " characters, max 1000)"),
            ("预测轮次 ", "Planned round "),
            (" 无效(允许 1–12)", " is invalid (allowed 1–12)"),
            ("任务计划已被更新(当前 revision ", "The task plan was updated (current revision "),
            ("),请重新读取后再修改", "); reload it before editing"),
            ("本轮任务已经结束,无法更新任务计划", "This turn has ended; the task plan can no longer be updated"),
            // Context
            ("当前单轮输入约 ", "This turn's input is about "),
            (" tokens,超过模型预算 ", " tokens, exceeding the model budget "),
            ("。原始消息已保留,请缩小文件/输入范围,或在设置中调大上下文窗口。", ". Original messages are kept; reduce the file/input scope or raise the context window in Settings."),
            ("上下文压缩未返回摘要,原始记录已保留,请重试。", "Context compaction returned no summary; original records are kept. Please retry."),
        ]
        for (zh, en) in replacements {
            text = text.replacingOccurrences(of: zh, with: en)
        }
        return text
    }
}
