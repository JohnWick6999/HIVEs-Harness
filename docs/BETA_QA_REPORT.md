# Beta 0.1.0 真实用户验收报告（CUA + 本地模型）

> 日期：2026-12-26 · 版本：v0.1.0-beta.1 · 环境：macOS 15（Apple Silicon）/ 本机 Ollama Flint
> 方法：通过 Computer Use 在隔离 QA Bundle 中模拟真实用户点击/输入/重启，并用 macOS **窗口级捕获** `screencapture -l <windowID>` 取截图。不接触真实 API Key。

## 1. 隔离测试环境

为避免触碰真实 Keychain / 用户数据，QA 使用独立 App Bundle 与隔离环境变量（已写入 [DEVELOPER_OPTIONS.md](DEVELOPER_OPTIONS.md)）：

```text
Bundle ID:        com.hiveharness.betaqa   (/tmp/hive-beta-qa/HIVE-QA.app，fresh UserDefaults)
HIVE_DATA_DIR:    /tmp/hive-beta-qa/data
HIVE_WORKSPACE:   /tmp/hive-beta-qa/workspace   (git 仓库，含 README / docs/USER_GUIDE.md)
HIVE_KEYCHAIN_SERVICE: com.hiveharness.betaqa   (空，无任何真实 Key)
模型:             Ollama 本地 Flint 40B（无需云端 API Key；未调用付费模型）
```

- QA 数据仅位于 `/tmp/hive-beta-qa/`；无真实 API Key、无真实用户工作区、无真实会话。
- 窗口级截图用 `screencapture -x -l <CGWindowID>`（或 `-x -o -l`）完成；窗口 ID 由 CUA 枚举得到。
- 成本截图中的 `deepseek-chat / gpt-4o-mini / unknown-model` 三条记录是**QA 演示 fixture**（仅写入 `/tmp` 的 QA 账本），用于展示按模型汇总/未定价提示；真实 QA 本地运行记录均为 `ollama-flint` 且 `$0`（`priced=true`）。
- 真实验证了两次本地模型任务：
  - 任务 A（旧会话）：模型执行 `list_dir/grep/read_file/glob` 4 类工具后回复（约 39s；run 64 事件）。
  - 任务 B（展示会话）：读取 `docs/USER_GUIDE.md` 后总结 HIVE 定位与新手建议（约 42s；调用 read_file 1 次；16,073 tokens；2 轮）。

## 2. 实际测试流程

| 流程 | 操作 | 结果 |
|---|---|---|
| 全新默认配置启动 | 新 Bundle ID（默认窗口 1040×720、侧栏 240pt、外观=跟随系统、默认设置页=外观） | 通过；首启无 Keychain 弹窗 |
| 主界面空状态 | 观察 workspace / 模型 / 输入区 / 建议卡片 | 通过（见问题 #8 文案） |
| 任务看板入口 | Header「任务」图标；添加任务后显示 `0/1`、`0/3` | 通过（见问题 #2/#3/#4/#5） |
| 任务看板添加 | 打开 popover → 添加任务 → 真实键盘输入 + 回车，连续添加 3 个任务 | 通过；`task_plans` revision 增长；本轮/下一轮分组正确 |
| 任务看板 >2 项 | 3 个任务时检查滚动与布局 | 通过（修复后 popover 370×302，滚动区 208pt 正常） |
| 真实对话 | 新会话输入中文任务并发送；等本地模型完成 | 通过；流式→最终回复、工具调用轨迹、AI 用量、缓存统计均更新 |
| 重启恢复 | 强制退出后重新启动，回到同一会话 | 通过（修复后只显示最终回复，不再出现一串「正在思考…」） |
| 设置分组 | 打开设置：常用 12 项（含工具/本地账号）+ 开发者选项 7 项（默认折叠）；默认外观 | 通过；开发者选项默认折叠，点击展开后 7 项可见；已截图 |
| 模型设置 | 查看本地 Ollama 模型、Agent 回退链、提供商/模型表单 | 通过；无 Keychain 提示（隔离 service） |
| 成本设置 | 查看预算/超限动作/fallback/报表/按模型/最近记录 | 通过（修复重复标签后）；预算 $5、统计/未定价提示正确 |
| 团队设置 | CLI 创建真实 worktree team session 后打开团队页；等待审查 | 通过（修复前崩溃，见 #1） |
| 帮助页 | 打开内置帮助；搜索/主题列表；新增 Beta 主题 | 通过 |
| 关于页 | 检查版本、GitHub 链接、Beta 提示 | 通过（修复 Alpha→Beta） |
| 工作台 | 打开工作台，列目录、选中 `README.md` 预览、关闭 | 通过 |
| 运行日志 | 打开 64 事件运行日志；模型/工具/成本/上下文事件与时间线回放 | 通过 |
| 插件市场 | 打开市场（内置 + GitHub/魔搭加载）、搜索框/来源切换/卡片 | 通过（网络加载约 4s） |
| App 退出/重开 | QA app 多次重启；目录/会话/任务/团队数据保持 | 通过；窗口位置恢复；无残留僵尸进程 |
| 窗口级截图 | `screencapture -l` main / popover / settings；README 素材 | 通过（截图见 `docs/assets/screenshots/`） |
| 首次引导（全新 defaults） | 3 步：功能概览 → 创建本地账号 `Beta Tester` → 条款/隐私必须勾选；Esc 不可关闭 | 通过；创建后侧栏显示 Beta Tester（不显示 OS 用户名） |
| 本地账号/重装恢复 | 删除 config.json 后同 Bundle 重启：引导检测已有账号 →「恢复设置并继续」→ 条款 → 完成；恢复 config 与 profile 一致 | 通过（修复 configExists 在 configStore.load 后被补写的问题）；password/Key 不在 profile |
| 折叠侧栏对齐 | 折叠后检查 plus/folder/会话/市场/工作台/日志/后台 图标 | 通过（修复会话 Menu 默认箭头：`menuIndicator(.hidden)` + fixedSize 40×36） |
| 开发者选项折叠 | 默认折叠（仅显示「开发者选项 7」+ 说明/chevron）；点击展开 7 项；再次点击收起 | 通过；CUA 截图 |
| 工具设置 | 打开 设置→工具：6 个本地工具开关默认开、在线增强默认关、Jina/Tavily、Key 字段 | 通过（页面/绑定 inspections；开关接线由单测 + mock AgentLoop 覆盖；未逐项点击所有开关） |
| 自动降级/成本门禁等 | 由 Core 单测 + CLI smoke 覆盖（OBS-1/COST-2/Team） | 通过；本 CUA 流程未接真实付费模型 |
| 在线工具 | Jina/Tavily 协议与鉴权、Key 分槽、SSRF、taint 集由测试覆盖；live Jina 尝试 | **live Jina 在当前网络 35s 超时**（保留 HIVE_ONLINE_TOOLS_LIVE=1 可选测试）；Tavily 无真实 Key（mock 覆盖）；不声称在线链路已真实成功 |

## 3. 发现的问题与修复

| # | 严重度 | 现象 | 根因 | 修复 |
|---|---|---|---|---|
| 1 | **P0 崩溃** | 存在团队会话时打开「设置→团队」App 直接 SIGABRT（`AttributeGraph precondition failure`） | `TeamView` 在 SwiftUI body 内同步调用 `TeamMergeService.review`（`Process.waitUntilExit` 嵌套 runloop + 视图更新重入）；`isTeamWorkspaceGitRepo` 也在 body 同步跑 git | 审查改为 `.task` + `Task.detached` 缓存；Git 仓库检测异步缓存；仅在「审查/重新审查」时后台跑 git。已 CUA 验证页面正常、审查结果加载、无崩溃 |
| 2 | P1 布局 | 早期 UX-1 胶囊在消息区右上角遮挡首条用户消息 | overlay 定位在消息流上方 | 改为 **Header「任务」入口 → popover 看板**；不再有消息区浮层；入口显示进度 |
| 3 | P1 布局 | 任务看板默认展开、半透明透出正文、行内 8 个控件把标题压成逐字换行 | `expanded = collapsedByDefault` 语义用反；卡片用超薄玻璃；行内控件过多 | 默认收起；实底跟随 windowBackground；行内只留 状态/标题/优先级/编辑/更多菜单；`TaskPanelPolicy.visibleItems` 隐藏已取消项 |
| 4 | P1 布局 | 看板 3 个任务时 popover 从 209pt 塌缩到 120pt，列表被裁切 | popover 内 `ScrollView` 无固有高度，仅 `.frame(maxHeight:)` 不足以撑开 | 可滚动分支显式 `.frame(height: 208)`；验证 3 任务时 popover 370×302，任务完整可浏览 |
| 5 | P1 入口 | Header 任务入口图标空白 | SF Symbol `checklist.badge.plus` 在当前系统不存在 | 改用可用的 `checklist` 图标 + 「任务」/进度文字；CUA 验证可见 |
| 6 | P1 重启 | 工具循环后重启，checkpoint 中空 assistant 占位与 tool 消息被逐条显示成「正在思考…」与原始工具输出 | `loadHistory` 直接展示 checkpoint 的全部内部消息 | 新增 `ChatReloadPresentation.visibleMessages`：保留 user、有内容/附件的 assistant、非空 system；存储/Agent 历史不变；新增单测 |
| 7 | P1 首启设置 | 更新签名后的真实 App 打开设置→模型时，读取全部 Provider Key 触发 macOS Keychain 授权并阻塞主线程 | 默认设置页=模型，`ModelsSettingsView.loadKeys()` 同步读全部 Keychain 项 | 默认设置页改为「外观」；首次用 Keychain 仍由系统弹窗授权（需用户点始终允许），但不再一进设置就触发；QA 用隔离 Keychain 验证无提示 |
| 13 | P1 对齐 | 折叠侧栏会话图标带默认向下箭头，与 40×36 其他图标不齐 | SwiftUI `Menu` 的 borderless 样式自动画 menu indicator | `.menuIndicator(.hidden)` + `.fixedSize()`，保留 40×36 label；CUA 验证对齐 |
| 14 | P2 设置 | 开发者选项 7 项常驻侧栏，干扰普通用户 | 无折叠 | 默认折叠（AppStorage `settings.developerExpanded`），标题带数量/chevron，点击展开；CUA 验证 |
| 15 | P1 首次体验 | 无首次引导/条款确认/本地可选账号 | — | 新增 OnboardingView 3 步（功能→可选本地账号→条款隐私必须同意）+ LocalAccountStore（非敏感设置快照可重装恢复）+ 设置→本地账号 + TERMS/PRIVACY；CUA 实测创建与恢复 |
| 16 | P2 隐私 | 侧栏显示 macOS 系统用户名（QA 截图曾出现真实系统用户名） | 使用 `NSUserName()` | 改为本地账号显示名或 `HIVE User`；全部旧截图/视频重做，公开内容不含系统用户名；旧提交经 amend + force-push 清理 |
| 17 | P1 对齐 | 折叠侧栏最下方用户头像明显比上方图标偏左 | 折叠态 footer 按 leading 排、宽度 36 且外层 padding 4 | 折叠态 40×36、`frame(maxWidth:.infinity, alignment:.center)`；CUA 截图确认头像中线与 plus/会话等一致（14-sidebar-collapsed） |
| 18 | P1 文档/引导 | 软件内说明冗长、无 HTML 完整帮助与选项深链 | 只有内置只读搜索帮助 | 新增 `docs/help/{en,zh}` 静态帮助站 + 软件内入口/话题直达 + `?` 按钮跳到 HTML anchor；新手引导/工具/账号文案精简；已 CUA 检查 Help 英文落地页 |
| 19 | P1 语言 | 界面仅中文，无引导语言选项 | 硬编码中文 | 默认 English；Onboarding 顶部 English/中文 可选（CUA 实测来回切换）；设置→外观→语言切换即时生效；**全部 App 界面英文**（主题、安全模式、模型切换、审批、全部设置页、菜单、占位符、错误/提示、帮助入口）；CUA 逐页 AX 扫描 CJK=0（含 Models/Agent/Cost/Team/Tools/Account/About/Rules/Automations/Ledger/Supply chain/MCP/Skills/Gateway/Personas/Memory）；模型指令型人格正文/第三方数据/用户内容除外 |
| 20 | P1 帮助 | HTML 帮助在 Safari `file://` 下无样式（父目录资源被拒）且 `?` 锚点被丢 | 共享 `../assets`、`NSWorkspace.open` file URL fragment | 按语言打包 assets + 重写链接；生成同目录 `anchor-<id>.html` 跳 `index.html#id`；Safari 实测样式完整、`?`→Tools 落 `#tools`（截图 15 / html-help-safari） |
| 8 | P2 文案 | 空状态写「没有配置 API Key 时…本地回退」，但当前使用本地 Ollama 模型 | 旧文案未覆盖本地模型 | 改为「云端模型需要 API Key;本地 Ollama 模型无需 Key,也可使用本地回退模式。」 |
| 9 | P2 文案 | 成本页「超限动作」重复显示两次 | `Text("超限动作")` + `Picker("超限动作")` 默认显示 label | Picker `.labelsHidden()` |
| 10 | P2 文案 | 关于页仍写 Alpha 0.1；外观页「0.55」与当前值矛盾 | 版本/推荐值文案未更新 | 关于页改 Beta 0.1.0 + 首个公开测试版 + GitHub 链接（品牌色）；外观改「推荐 0.55」 |
| 11 | P2 视觉 | 关于页 GitHub 链接是系统蓝，和琥珀品牌不统一 | Link 默认 tint | `.tint(HiveTheme.amberDeep)` |
| 12 | P2 CLI | `hive team run --task "文档：…"` 中文冒号不会被拆成标题/prompt，显示 task-1 | CLI 按 ASCII `:` 拆分 | 已知小限制；建议用 ASCII `:`（Beta 文档注明） |

所有修复均在当前分支；新增/更新测试：`TaskPanelPolicyTests`、`ConversationTurnsTests`（reload 过滤）、`LocalAccountTests`（3）、`UtilityToolsTests`（5）、`OnlineToolsTests`（3，其中 live Jina 1 个默认 skip）、`ToolWiringTests`（3，含真实 AgentLoop 调 calc / 在线注册边界）。最终全量：**408 tests in 83 suites passed**（live 测试默认跳过；Build/Secret scan 见发布记录）。

## 4. 未覆盖 / 已知限制（不要误读为已验证）

- **未调用真实付费云端模型**：CUA 真实模型链路使用本机 Ollama Flint；云端 Provider/Keychain 授权流程仅观察了系统提示与阻塞现象（未替用户授权）；Cloud API 错误/限流/重试仍建议自测。
- **Mac CUA（控制本机 App）未实现**：本次 Computer Use 是 QA 手段，不是产品功能；帮助/README 已明确说明。
- 只测了 **深色系统外观**（跟随系统）；浅色主题、不同窗口尺寸/字体缩放、VoiceOver 未系统测试。
- 未自动测试：附件上传、Office 预览、审批卡完整交互、ask_user 向导、后台任务、Hooks/Automations 触发、MCP 连接、插件安装/卸载、供应链隔离、浏览器（由既有 live 测试覆盖）、Eval 真实 rerun。
- 团队合并/冲突/降级/成本门禁/OTLP 导出由 Core 单测 + CLI smoke 覆盖；CUA 仅验证团队页加载与审查显示（CLI seed 的 team 是本地回退任务，无文件改动，ahead=0）。
- 未做自动化 UI 测试/截图回归/性能/soak/并发；Beta 仍有已知限制（Mac CUA、公证/自动更新、DSH 自动发现、worktree 清理、重启后团队恢复等）。
- **Keychain 系统授权弹窗只能由用户操作**：首次读取已保存 Key 时会弹出 macOS 授权；请点「始终允许」并确认来源是 HIVE's Harness。测试自动化没有替用户点击任何系统安全提示。
- 真实 App（bundle `com.hiveharness.app`）当前用户数据未被 QA 修改；QA 数据在 `/tmp/hive-beta-qa/`（可删除）。

## 5. 资产与证据

- 窗口级截图：`01-chat.png`…`06-cost.png`（早期 QA 构建；保留为真实本地模型/团队/成本证据；界面文案随后的完整英文化已落地）、`07-onboarding.png`（English 默认引导 + 语言选择）、`08-local-account.png`（EN 本地账号）、`09-tools.png`（EN 工具/在线增强）、`10-onboarding-restore.png`（EN 检测账号恢复）、`11-appearance.png`（EN 语言切换）、`12-chat-en.png`（EN 主界面）、`13-help-en.png`（EN 帮助入口/话题直达）、`14-sidebar-collapsed.png`（折叠侧栏头像对齐）、`15-html-help.png`（内置 HTML 帮助在 Safari 的渲染）。所有截图/视频不含系统用户名/真实 Key/真实用户数据。
- 视频/海报：`docs/assets/media/hive-beta-demo.mp4`（17.7s / 1600×900 / H.264；基于窗口级截图与滑动转场，无旁白）、`hive-beta-demo-poster.png`；生成脚本 `scripts/make_beta_media.py`。
- 图标：`design/icon/` + `docs/DESIGN_ICON.md`；App bundle 已带 `AppIcon.icns`。
- 发布包校验与 SHA256 见 GitHub Release 与 `dist/SHA256SUMS.txt`（构建时生成）。
