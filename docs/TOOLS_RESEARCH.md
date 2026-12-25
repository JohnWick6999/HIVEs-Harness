# HIVE 实用工具与在线增强调研（TOOLS_RESEARCH）

> 检索/撰写日期：2026-12-26（Asia/Shanghai）。价格、免费额度、限速与接口字段会变化，接入/发布前须复核官方页面。
> 盘点基线：当前工作树（含未提交 WIP：`UtilityTools.swift`、`OnlineTools.swift`、`ToolSettings.swift`、`ToolsSettingsView.swift`、`ToolsTests.swift`）。WIP 仍在演进，最终以代码为准。
> 范围：只做调研与可执行设计，不改代码、不构建、不调用付费 API。文中 Key 一律为 `sk-xxxxxxxx` 占位；仓库不含真实 Key。

## 0. 推荐结论

1. **本地工具保留 WIP 的 6 个**：`calc`、`json_query`、`datetime`、`hash_text`、`diff_text`、`regex`；纯本地/只读、默认开启、总开关 + 单项禁用。它们解决"算一下 / 查 JSON / 当前日期 / 校验和 / 对比文本 / 正则替换"这些小任务，避免为一件小事进入 `shell` 或 `run_command`；主流编码 Agent 普遍把这部分交给 shell/MCP，HIVE 本地补齐是差异化而非重复造轮子。
2. **在线首选维持 WIP 的两个 provider**：`jina`（默认，仅 `web_extract`，可免 Key）与 `tavily`（`web_extract` + `online_search`，需 Key）。在线默认关闭；只注册于**完全控制 + 审批**；Key 仅 Keychain。先接它们符合"免 Key 的正文提取 + 托管的搜索/提取一体"的最小组合。
3. **SearXNG 是下一优先的在线 provider，不是本轮第一**：自托管、免 Key、隐私最好，但需要用户有实例、且 `format=json` 默认关闭；建议下一步以 `searxng_jina` 组合（SearXNG 搜索 + Jina 提取）接入，届时应重新启用 `online_endpoint` 作为 SearXNG 基址并配套私网/HTTPS 校验。
4. **不首接** Brave/Exa/Firecrawl，也不接 Composio/Arcade/Toolhouse 这类工具集成平台：前者是更多同类搜索/抓取 provider，后两者是账号/OAuth/工具执行层，超出"加几个实用工具"的边界；长尾能力优先交给已有的远程 MCP。
5. **发布前必须补的缺口**：在线失败显式回退/提示；审批文案明确目标 provider/host（`ApprovalTarget` 目前仍只返回工具名）；在线工具单项开关；AgentLoop 端到端 taint/审批测试与文档。WIP 已补上 `EgressGuard`、按 provider 分槽 Key、官方端点限制，但仍需验收。
6. **下一批本地候选**：`csv_query`（读写 CSV、筛选/排序/选列/限行；价值高，工作量为 RFC 4180 解析与安全查询子集）。`archive`、图片元信息、更多文本工具本轮不做。

## 1. HIVE 现有工具盘点

### 1.1 基线工具（已接入；来源：`Sources/HiveHarnessCore/Agent/AgentLoop.swift`、`Sources/HiveHarness/AppState.swift`、`docs/FEATURES.md`）

| 类别 | 工具 | 现值与边界 |
|---|---|---|
| 文件与检索 | `read_file`、`write_file`、`edit_file`、`list_dir`、`glob`、`grep`、`read_pdf` | 三模式均可读工作区外路径；安全模式仅写工作区；完全控制外写需审批；`read_pdf` 按页提取文本 |
| 命令执行 | `run_command`、`shell`、`run_local_agent` | `run_command`：策略白名单 + Seatbelt，sandbox 可用且默认禁网；`shell`、`run_local_agent`：macOS、完全控制 + 审批 |
| 联网 | `http_get`、`web_search` | `http_get` 为完全控制 + 审批的原始 HTTP（DNS pin、公网校验、约 16k 字符输出）；`web_search` 为内置 DuckDuckGo HTML 抓取，完全控制 + 审批；**不存在 `web_fetch`**，`web_extract` 由 WIP 新增 |
| 文档与 Office | `office_read`、`office_create`、`office_export_pdf` | macOS、需 Microsoft Office 16+、完全控制 + 审批；读取 docx/xlsx/pptx 并导出 PDF |
| 过程与记忆 | `todowrite`、`todoread`、`search_memory`、`add_memory`、`list_skills`、`run_skill`、`create_plugin`、`ask_user` | 任务面板、Memory v2、技能与声明式插件、澄清提问（`ask_user` 需注入 handler 且未关闭） |
| 子代理与代码理解 | `run_subagent`、`run_subagent_cluster`、`spawn_background_task`、`repo_map`、`symbol_search`、`diagnostics` | 子代理只读、不递归；SourceKit-LSP 诊断；`run_subagent*`/技能/插件通过 `extraTools` 注入 |
| Git 与浏览器 | `git_workflow`、`browser_open`、`browser_interact` | Git 变更/远端操作走审批；浏览器默认双关（全局 `browserEnabled` + `.hive/browser.json`），仅完全控制、逐动作审批、域名 allowlist、CDP 拦截 |
| MCP | `mcp__<server>__<tool>` | stdio 与 Streamable HTTP；`servers.json`；仅完全控制 + 每次审批；协议版本 `2024-11-05` |

补充：`WorkMode.readOnlyTools` 决定 chat 可见集；`externalExecutionTools` 决定 full-only 与审批；`ToolSelector` 按整段用户历史裁剪工具；`gatewayReadOnlyTools` 是本地网关/headless chat 的更窄白名单。

### 1.2 WIP 新增（本文快照时工作树已有，未提交；需以最终提交为准）

| 新增项 | 工具 | 行为、开关与现状 |
|---|---|---|
| 本地实用工具 | `calc`、`json_query`、`datetime`、`hash_text`、`diff_text`、`regex` | `UtilityTools.swift`；只读/纯本地；接入 `AgentLoop.buildDefaultTools`、`WorkMode.readOnlyTools`、`ToolSelector.core`；`ToolSettings.utility_tools_enabled` + `disabled_tools` 控制；不在 `gatewayReadOnlyTools`；`ToolsSettingsView` 有 6 个开关；`ToolsTests.swift` 有纯逻辑测试 |
| 在线增强 | `web_extract`（Jina/Tavily）、`online_search`（仅 Tavily） | `OnlineTools.swift`；`online_enabled` 默认 `false`；仅 `online_enabled=true` 时注册；全在 `externalExecutionTools`（完全控制 + 审批）；`online_provider` 默认 `jina`；Key 按 provider 从 Keychain `tools.jina.api_key` / `tools.tavily.api_key` 读取；`ToolsTests.swift` 有 mock/接线测试；**已接入 EgressGuard、按 provider 分槽 Key、官方固定端点；快照时仍缺回退、在线单项开关、审批 provider 文案与 AgentLoop 端到端 taint 测试** |

设计盘点：本地六件套的命名以 WIP 为准（`datetime` 而非 `datetime_now`；在线搜索是独立的 `online_search`，不改写既有 `web_search`）；`AppConfig.tools` 为扁平 `ToolSettings`（snake_case 落盘），不是嵌套 `online` 对象。另：截至本文快照，`README.md`/`docs/FEATURES.md` 尚未写入这些工具，落地后需同步。

### 1.3 已确认的缺口（以本文快照为准；后续若已修复，以代码与测试为准）

- **工具面**：无 `csv_query`（CSV/TSV 筛选、排序、投影）；无归档/解压、图片元信息/OCR、日期运算、单位换算、Notebook 编辑；`calc` 用 `Double`，不是精确十进制/货币计算器；`hash_text` 有 SHA-1/MD5 但无 SHA-512；`diff_text` 是简化 unified 输出（无 context 行/自定义标签）；`regex` 输入上限 2 MB、无超时，存在 ReDoS 风险。
- **在线 provider**：仅 Jina Reader 与 Tavily；无 SearXNG、Brave、Exa、Firecrawl；Tavily 未接 keyless；`online_search` 失败不自动回退内置搜索；`web_extract` 失败只抛错，无面向用户的替代建议；无 provider 健康检查/测试连接；无额度/费用提示；在线两工具无**单项**开关（`disabled_tools` 只覆盖本地六项，只能整组/provider 切换）。
- **安全接线**：WIP 已把 `web_extract`/`online_search` 加入 `EgressGuard.untrustedWebTools` 与 `outboundWebTools`，并补了静态断言与 Key 分槽测试；**仍缺 AgentLoop 端到端验证**（提取成功后下一次外发强制新鲜审批）。`ApprovalPolicy` 仍默认只返回工具名，审批 detail 未明确 provider/host。
- **Key 与端点**：WIP 已按 provider 分槽 Key（`tools.jina.api_key`/`tools.tavily.api_key`），UI 切换 provider 时清空输入；`onlineEndpoint` 由 `AgentLoop` 传空，工具只接受官方 host 的 HTTPS override，否则回退官方端点。**残余**：未知 provider 经 `normalizedProvider` 静默落到 `jina`；`onlineEndpoint` 尚无显式的自托管安全路径；`URLSession.shared`、无显式禁 cookie/重定向策略、无响应大小上限（`maxTargetBytes` 未使用）、错误摘录 400 字符。
- **远程 MCP**：已能覆盖静态 header 的远程 MCP，但没有 OAuth/动态注册；`protocolVersion=2024-11-05`；header 明文在 `servers.json`；仅完全控制 + 审批；无按工具白名单；MCP 结果不在 taint 集合内。
- **UI/测试**：没有连接测试、费用/额度提示；项目无 SwiftUI 测试 target；`ToolsTests.swift` 尚未覆盖 AgentLoop 端到端 taint/审批、回退、自定义端点拒绝、响应上限等安全用例（EgressGuard 静态断言、Key 分槽断言已有）。

## 2. 主流 Agent 对照

| 产品 | 工具面（官方文档；详见来源） | 对 HIVE 的启示 |
|---|---|---|
| Claude Code [S1] | `Read`/`Write`/`Edit`/`Glob`/`Grep`/`Bash`/`WebFetch`/`WebSearch`/`Agent`/`Skill`/任务/`LSP`/`NotebookEdit`/`AskUserQuestion`；WebFetch 返回适合模型的页面内容，WebSearch 不抓取页面；官方称搜索后端不可配置，换 provider 用 MCP | 可读正文提取是标配；HIVE `web_extract` 补位。换搜索 provider 走 MCP 是主流路径，HIVE 两者都有空间。工具白名单/权限规则对应 `ToolSettings` |
| OpenAI Agents SDK [S2] | Hosted tools（WebSearchTool、FileSearchTool、CodeInterpreterTool、HostedMCPTool 等）与本地/运行时工具（ComputerTool、ApplyPatchTool、ShellTool）、FunctionTool、agents-as-tools | 在线能力作为显式工具边界；hosted 执行意味着数据出机，HIVE 的默认关闭 + 审批 + 数据说明符合此方向 |
| OpenAI Codex [S3] | `shell`、`apply_patch`、`update_plan`、`view_image`、`web_search`；`tools.web_search` 可配置（缓存/实时等）；支持 MCP | 检索 + 文件 + 终端 + 计划覆盖；视图/图片、notebook、完整 LSP 是 HIVE 可择机补的差异化项 |
| Cursor [S4] | 代码库/网页搜索、编辑并应用、终端命令、Fetch Rules、浏览器控制 | 仍是"本地工作区 + 搜索 + 终端"组合；在线搜索/提取只是工具面的一部分，核心是权限与体验 |
| OpenHands [S5] | `terminal`、`file_editor`、`task_tracker`、`browser_tool_set`、`finish`、`think`；可按 agent 配置工具集 | 工具可按任务裁剪/配置；HIVE 的 `ToolSelector`、工作模式、单项开关同类 |
| Goose [S6] | 扩展即 MCP；Developer 默认含 `shell`/`write`/`edit`/`tree`/`read_image`；内置 Computer Controller、Memory、Auto Visualiser、Analyze、Todo、Skills、Summon；可逐扩展开关 | 开关粒度到单个扩展/工具；HIVE 设置 → 工具页与 `ToolSettings` 方向一致；图片/可视化暂不接 |
| Cline [S7] | `read_files`、`search_codebase`、`run_commands`、`fetch_web_content`、`apply_patch`/`editor`、`skills`、`ask_question`、`submit_and_exit`；工具策略可 ask/auto/禁用；MCP | `fetch_web_content` 对应 `web_extract`；工具级禁用与审批是常见产品实践 |
| Continue [S8] | Plan 模式只读：`read_file`、`ls`、`glob_search`、`grep_search`、`fetch_url_content`、`search_web`、`view_diff`、`view_repo_map`、`codebase_tool`；Agent 模式加写文件/终端/规则块 | `view_diff` 与 `fetch_url_content` 证明 diff 工具和正文提取是主流预期；Plan 只读对应 HIVE chat/只读工具集 |
| Aider [S9] | 非工具循环：斜杠命令 `/web`（网页→Markdown）、`/diff`、`/lint`、`/test`、`/run`、`/map`、`/read-only`；自动 lint/test 反馈 | `/web` ≈ `web_extract`，`/diff` ≈ `diff_text`；自动 lint/test 闭环值得后续参考 |

**对照结论**：文件/终端/搜索/计划/子代理/MCP 已是共同底座，HIVE 覆盖度足够；HIVE 的明显价值增量是**可读网页提取**与**离线小工具**。6 个本地小工具并非头部编码 Agent 的一等内置项（通常交给 shell/MCP），但正好补 HIVE 在安全模式/low-risk 场景的空白。真正的短板不在工具数量，而在**在线数据边界、审批/taint 闭环、失败回退与 provider 选择**这些"最后一公里"。

## 3. 候选新工具评分表

评分 1–5：价值越高、安全风险越低、离线可测性越好、实现成本越低（5=省力）越高；合计只用于同层排序。"安全"按完成本文加固后的风险估计。当前状态以本文快照为准。

| 候选 | 状态/类型 | 价值 | 安全 | 离线可测 | 成本(5=低) | 合计 | 决策 |
|---|---|---:|---:|---:|---:|---:|---|
| `calc` | WIP，本地 | 5 | 4 | 5 | 5 | 19 | 保留（标明 Double 精度边界） |
| `json_query` | WIP，本地 | 5 | 4 | 5 | 4 | 18 | 保留（路径是子集，不宣称完整 JSONPath） |
| `datetime` | WIP，本地 | 4 | 5 | 5 | 5 | 19 | 保留（只读当前时间，不做日期运算） |
| `diff_text` | WIP，本地 | 4 | 5 | 5 | 4 | 18 | 保留（简化 unified diff） |
| `hash_text` | WIP，本地 | 3 | 5 | 5 | 5 | 18 | 保留（SHA-256 主用；MD5/SHA-1 仅校验） |
| `regex` | WIP，本地 | 4 | 3 | 5 | 4 | 16 | 保留，但必须先收紧输入/模式上限与 ReDoS 说明 |
| `web_extract` | WIP，在线 | 5 | 3 | 3 | 4 | 15 | 保留；审批/taint/回退优先补 |
| `online_search` | WIP，在线 | 4 | 3 | 3 | 4 | 14 | 保留；补回退与 provider 信息 |
| `csv_query` | 未做，本地 | 4 | 4 | 5 | 3 | 16 | **下一批首选**（RFC 4180 + 安全查询子集） |
| `archive`/解压 | 未做，本地 | 3 | 1 | 5 | 2 | 11 | 不做：zip-slip、符号链接、解压炸弹 |
| `image_metadata` | 未做，本地 | 2 | 4 | 4 | 2 | 12 | 暂缓：价值/频率低，需 ImageIO 与更多格式测试 |
| 本地 HTML 正文提取 | 未做，本地 | 4 | 4 | 4 | 2 | 14 | P2：可作为 `web_extract` 的无第三方回退，但正文质量/维护成本高 |

## 4. 工具清单（当前 WIP 的输入/输出草案）

所有工具沿用 `Tool` + `ToolSpec`（JSON Schema 参数）与纯文本 `ToolResult`；不新增结构化输出协议。`*`=必填。

| 工具 | 类型 | 开关 | 输入（JSON 草案） | 输出 / 行为 | 风险与边界 |
|---|---|---|---|---|---|
| `calc` | 本地 | `utility_tools_enabled` + `disabled_tools` | `{"expression":"(1+2)*3/4"}`；支持 `+ - * / % ^`、括号、一元符号、`sqrt/abs/round/floor/ceil/log/ln/sin/cos/tan/min/max`、`pi/e` | 算术求值；十进制文本（如 `2.25`）；除零、非有限值、未知函数/标识符抛 `ToolError` | 递归下降、不执行任意代码；**用 Double**、约 12 位有效数字，不适合精确货币/大整数 |
| `json_query` | 本地 | 同上 | `{"json":"{...}","query":"users[0].name"}` 或 `{"path":"data.json","query":"..."}`；`query` 可空（美化 JSON）；支持 `.key`、`[n]`、`["key"]`、`[#]`/`[length]`、`$.` 前缀 | 查询/美化 JSON；标量原文或排序美化 JSON；8,000 字符截断；无效 JSON/路径/越界抛错 | 非完整 JSONPath/JSON Pointer；不含过滤器/通配符；路径读取走 `FileAccessPolicy`，2 MB 上限；不支持点号键（用 `["a.b"]`） |
| `datetime` | 本地 | 同上 | `{"timezone":"Asia/Shanghai","format":"iso8601"}`；`format`：`iso8601`（默认）/`date`/`time`/`unix`/`human` | 当前日期时间；`timezone` + `weekday`；支持注入 `dateProvider` 供测试固定时钟 | 只报"现在"，不做日期加减/时区换算；未知时区报错；依赖系统时钟 |
| `hash_text` | 本地 | 同上 | `{"text":"hello"}` 或 `{"path":"file.bin"}`；`algorithm`：`sha256`（默认）/`sha1`/`md5` | 计算校验摘要；`算法: 十六进制摘要\nbytes: N`；文件上限 10 MB | SHA-1/MD5 只用于旧校验和，禁止宣传为密码/签名安全；tool trace 会记录 `text`，不要输入密钥；不做 HMAC/sha512（可后续加） |
| `diff_text` | 本地 | 同上 | `{"a":"旧文本","b":"新文本"}` 或 `{"path_a":"old.txt","path_b":"new.txt"}` | 对比两段文本；简化 unified 行 diff；相同返回 `无差异(行内容相同)`；12,000 字符截断 | 无 context/行号精细 hunk；超大输入（n×m>4,000,000）退化为逐行替换；仅读文件、不写 |
| `regex` | 本地 | 同上 | `{"pattern":"...","mode":"match\|replace","text":"..."\|"path":"...","replacement":"$1", "case_insensitive":true,"multiline":true,"dot_matches_newlines":true,"limit":20}` | 匹配/替换文本；match：计数、匹配文本、位置与捕获组；replace：替换后文本（12,000 截断） | NSRegularExpression；**ReDoS 风险**；输入上限 2 MB、pattern 无上限、无超时，建议降到 64 KiB 输入、256 字符 pattern；仅返回文本，不写文件 |
| `web_extract` | 在线 | `online_enabled` + provider（**无单项开关**） | `{"url":"https://example.com/a","max_chars":8000}`（500–20,000，默认 8,000） | 抽取网页正文；前缀 `来源: URL (via Jina Reader/Tavily)` + 正文；截断提示 | 仅公网 http/https、拒绝 userinfo/私网（`URLSafety.validate`）；provider 由设置选定；完全控制 + 审批；WIP 失败不自动回退；无 JS 交互/cookie/登录/批量 |
| `online_search` | 在线 | `online_enabled` + provider=`tavily`（**无单项开关**） | `{"query":"...","limit":5}`（1–10） | 在线搜索；`[n] 标题\nURL\n摘要`；Tavily `basic` 搜索；10,000 字符截断 | 仅 Tavily（当前需 Key）；完全控制 + 审批；WIP 失败不自动回退；摘要/标题是外部不可信内容，可能含提示注入 |

下一批 `csv_query` 草案（未实现）：输入 `{"path":"data.csv","delimiter":",","header":true,"columns":["region","revenue"],"where":{"column":"region","op":"eq","value":"华东"},"sort":{"column":"revenue","order":"desc","numeric":true},"limit":20,"offset":0}`；输出 Markdown/TSV 表 + `rows / total`；仅支持 `eq/neq/contains/gt/gte/lt/lte`，不做 SQL/表达式；上限 5 MB / 2 万行、仅读文件、走 `FileAccessPolicy`；复用 `utility_tools_enabled` + `disabled_tools`。

## 5. 工具设置与 UI

**配置（当前 WIP，落盘字段为 snake_case）**：

```json
{
  "tools": {
    "utility_tools_enabled": true,
    "disabled_tools": [],
    "online_enabled": false,
    "online_provider": "jina",
    "online_endpoint": ""
  }
}
```

| 字段 | 默认 | 语义 / 安全要求 |
|---|---|---|
| `utility_tools_enabled` | `true` | 仅管 6 个新增本地工具；不影响核心读写/记忆/计划/审批工具；关闭后 `calc` 等完全不注册 |
| `disabled_tools` | `[]` | 单项禁用，优先于总开关；只接受 `utilityToolNames` 中的名字；UI 写入排序后的稳定列表 |
| `online_enabled` | `false` | 在线增强总开关；**默认关闭**；开启后仍只在 full 模式注册，并受审批；不授予任何模式权限 |
| `online_provider` | `"jina"` | `jina`：`web_extract`（可免 Key）；`tavily`：`web_extract` + `online_search`（需 Key）；未知值目前会被 `normalizedProvider` 静默映射到 `jina`，建议改为校验失败/关闭 |
| `online_endpoint` | `""` | 保留给未来自托管端点；**当前实现忽略它**：`AgentLoop` 传空，工具只接受 provider 官方 host 的 HTTPS，否则回退官方端点 |
| Keychain `tools.jina.api_key` / `tools.tavily.api_key` | 无 | 按 provider 分槽；不在 config/profile/日志/导出中；`AppState.setOnlineToolsKey(provider:)` 写入/删除；示例 `sk-xxxxxxxx`；旧常量 `tools.online.api_key` 仅兼容保留、不再读取 |

**对任务建议字段的对照**：WIP 选择扁平 snake_case（`utility_tools_enabled`/`online_enabled`/`online_provider`/`online_endpoint`），而非 `{enabled, disabled, online:{...}}`；兼容旧配置已做 `decodeIfPresent`。本轮不建议改结构（迁移成本）。v1 只做检索/抽取，不需要 `model`；不保存自由 `apiKeyKeychain` 名（固定 Keychain key，避免配置被指向 `llm.api_key` 导致密钥外发）。

**UI 现状**：`ToolsSettingsView` 已接入设置 → 常用 → **工具**（非开发者折叠区），含本地工具总开关与逐项开关、在线开关与 provider 选择、按 provider 的 Key 显隐/保存/清除、数据外发提示、关闭在线按钮。仍需补齐：

- **Key 隔离与官方端点（WIP 已修，需验收）**：Key 按 provider 分槽，切换时清空输入；`onlineEndpoint` 忽略，官方 host 之外的 override 被拒。仍建议用 ephemeral URLSession（禁 cookie/缓存）、限制重定向与响应大小，并验证明文日志/错误串不含 Key。
- **审批与 taint（部分已修）**：`EgressGuard` 已纳入在线工具、`ToolsTests` 有静态断言；仍需**端到端**测试证明成功提取/搜索后下一次外发强制新鲜审批，并在审批 detail 明确显示 provider + 主机 + 查询/URL（如 `[provider: Tavily · api.tavily.com]`）；`ApprovalTarget.describe` 建议为 `web_extract:<provider>:<host>`（或等价键）。
- **回退（高优）**：`online_search` 失败时可显式回退内置 `web_search`，结果前加 `[在线 Tavily 失败，已回退内置搜索：HTTP 429]`；可在 `ToolSettings` 增 `online_fallback_to_builtin`（默认 true，旧配置兼容）或本轮固定回退。`web_extract` **不要自动换第二家第三方**（未经同意的数据外发），返回明确错误 + 建议 `http_get`/`browser_open`；无 Key/关闭时不注册，而不是给模型 `unknown tool`。
- **在线单项开关**：让 `disabled_tools` 也接受 `web_extract`/`online_search`（或单独 `disabled_online_tools`），总开关优先；UI 增加两个子开关，便于"要搜索不要提取"或只关某一个工具。
- **其他**：增加"测试连接"（Jina 可免 Key；Tavily 会消耗 credit，需提示）与额度/成本说明；为自托管 provider 留出显式 `onlineEndpoint` + 允许私网开关的安全路径（当前忽略）；全部仅对新运行生效。
- **UI 测试**：项目无 UI 测试 target，不引入 SwiftUI 测试框架；把 `ToolSettings.isUtilityEnabled`、provider 归一化、Key 槽选择、回退选择抽到 Core 做单测，UI 做手测清单（第 7 节）。

## 6. 在线 API 对比表、推荐方案与接口契约

### 6.1 对比表（检索时页面；金额/额度以官方为准）

| 方案 | 类型 / 许可 | 免费额度与 Key | 数据会发给谁（隐私） | Swift 接入 | 对 HIVE 的结论 |
|---|---|---|---|---|---|
| **Tavily** [S10–S15] | 托管搜索 + 提取；闭源 | 免费 1,000 credits/月；Basic Search 1 credit/次；Extract 每 5 个成功 URL 1 credit；Bearer Key；另有 keyless 头（限速，WIP 未接） | Tavily + 其搜索索引/基础设施；隐私政策（2025-11-24）称可能用部分查询数据改进响应，除非另有合同 | POST JSON，解析简单；错误码/重试头完整 | **托管首选（已接）**；搜索+提取一体，但 Key 与隐私成本要明示 |
| **Jina Reader** [S16–S17] | 托管 URL→Markdown；代码仓库 Apache-2.0，模型/On-Prem 另有商业许可 | 基础免 Key（限速）；可选 Bearer Key 提升限额并按输出 token 计费 | Jina 服务端抓取目标 URL；URL 与页面内容离开本机；无 Reader 专属保留承诺可依赖 | GET `r.jina.ai/<URL>`，支持 JSON/`X-Return-Format`；一行集成 | **默认提取 provider（已接）**；免 Key 起步最顺；别宣传为全开源/零成本 |
| **SearXNG** [S18] | 自托管元搜索；开源 | 免费、无 Key；需自备实例 | 自托管者是用户；上游搜索引擎从实例 IP 收到查询；公共实例管理员不可信 | GET/POST，`format=json` 必须在 `settings.yml` 的 `search.formats` 开启（默认仅 html，返回 403）；响应字段可用 `results[].{title,url,content,engine 或 engines}` | **下一优先（隐私向）**；无 Key、无需账号，但有部署/JSON 配置成本 |
| Brave Search API [S19] | 托管搜索 | $5/1,000 次，含 $5/月免费额度；`X-Subscription-Token` | Brave | GET JSON，简单 | 以后；只搜索、再加一个账户/账单与 provider，不是本轮最缺 |
| Exa [S20] | 托管语义搜索 + 内容 | Starter 免费额度（检索时 $10 credits/月）；Bearer 或 `x-api-key` | Exa | POST JSON，简单 | 以后；偏研究/语义检索，不是通用网页提取首选 |
| Firecrawl [S21] | 托管 + 开源自托管；爬取/抓取 | 免费 500 次搜索或 1,000 页抓取；Bearer Key；自托管需运维 | Firecrawl 或自托管方 | POST `/v2/scrape`，JSON；自托管较重 | 以后；需要整站 crawl/JS 渲染时再评估，本轮过重 |

| 方案 | 定位 | 成本/账号 | 与 HIVE 的关系 |
|---|---|---|---|
| Composio [S22] | 2,000+ app toolkits 的 OAuth/工具调用层 | Hobby 免费 100,000 次工具调用/月；账号 + 连接 | 不是搜索/提取内容 API；接入引入 SDK/账号/OAuth 面，**不建议本轮**；单点需求用远程 MCP/自有 provider |
| Arcade [S23] | 托管工具调用/鉴权平台 | 有免费档；额度/定价以官网为准 | 同类集成层，不是内容 provider；**不首接** |
| Toolhouse [S24] | 当前文档聚焦 agent workers / agent runs | 账号/API Key；额度以官网为准 | 不是通用在线搜索工具 API；不匹配本轮需求 |
| **远程 MCP**（HIVE 已有） | MCP 远程工具；Streamable HTTP | 由所连 server 决定 | 已覆盖长尾与集成层；见 6.3，不需为每个 provider 写原生 adapter |

### 6.2 推荐方案：首选与备选（明确推荐）

- **本轮确定（与 WIP 一致）**：本地 6 件套；在线 `jina`（默认，提取，免 Key 可起步）+ `tavily`（搜索 + 提取，需 Key）。这是"1–2 个最值得先接"的组合：Jina 把网页→正文的门槛降到零 Key，Tavily 用统一 REST 补上在线搜索与更强的托管提取。
- **下一优先**：**SearXNG**。建议下一个 provider 值设为 `searxng_jina`（或拆分搜索/提取 provider）：`online_search` 走未来重新启用的 `online_endpoint` 的 SearXNG，`web_extract` 走 Jina；无需新 Key。不做公共实例默认地址；只允许用户显式 endpoint，默认要求 HTTPS/公网，自托管 loopback/LAN 需单独 `allow_private_endpoint` 开关与警告。Tavily keyless 可作为无 Key 的轻量补充（`X-Tavily-Access-Mode: keyless`，限速；文档称响应结构一致），优先级低于 SearXNG。
- **暂不首接**：Brave（只有搜索、需订阅）、Exa（语义研究）、Firecrawl（整站爬取/重运维）、Composio/Arcade/Toolhouse（工具集成平台，非内容检索）；长尾交给远程 MCP。若团队只允许"一个托管服务"，选 **Tavily**；若"完全不想放自己 Key"，选 **Jina Reader + SearXNG**。

**接口契约（当前 WIP + 推荐补齐）**

- **Jina Reader（已接）**：`GET https://r.jina.ai/<完整目标 URL>`；头 `Authorization: Bearer sk-xxxxxxxx`（可选）、`Accept: text/plain`（WIP；推荐 `Accept: application/json` 以拿 `data.title/url/content`，或 `X-Return-Format: markdown`）、`User-Agent`。WIP 纯文本模式只依赖 HTTP 非 2xx/空正文；若改 JSON 模式，需同时检查 HTTP 状态与响应 `code`，解析 `data.content` 或纯文本。**只发 URL，不附 Cookie/本地内容**；URL 可能含敏感查询参数，UI 要提醒。
- **Tavily Extract（已接）**：`POST https://api.tavily.com/extract`，`Authorization: Bearer sk-xxxxxxxx`，JSON `{"urls":["https://example.com/a"]}`；WIP 仅发 `urls`（默认 basic、markdown）。可用参数：`extract_depth:"basic"`、`format:"markdown"`、`include_images:false`（减少负载）；响应 `results[].raw_content` 与 `failed_results[].error` **两者都要检查（HTTP 200 也可能部分失败）**；`usage.credits` 可选解析。错误：`400/401/429/432/433/434/500`；429 可带 `Retry-After`——本轮不自动重试，避免意外消耗。
- **Tavily Search（已接 `online_search`）**：`POST https://api.tavily.com/search`，Bearer；JSON `{"query":"...","search_depth":"basic","max_results":5}`（WIP），建议加 `"include_answer":false,"include_raw_content":false,"include_images":false,"auto_parameters":false` 控制成本/输出；响应 `results[].{title,url,content}`、可选 `usage.credits`、`request_id`；错误同上。Basic 1 credit/次，Advanced 2 credits/次；keyless 用 `X-Tavily-Access-Mode: keyless` 替代 Authorization（WIP 未接）。
- **SearXNG（下一）**：`POST {endpoint}/search`，`Content-Type: application/x-www-form-urlencoded`，表单 `q=...&format=json&language=...&safesearch=1`（避免查询词进 URL 日志）；`Accept: application/json`。先检查 `search.formats` 含 json，否则 403 明确提示"实例未开启 JSON API"。解析 `results[].{title,url,content,engine|engines}`、`unresponsive_engines`；仅取 http/https 结果。公共实例只在用户显式提供时使用。

### 6.3 远程 MCP：HIVE 已覆盖到什么程度

`MCPClient` 支持 stdio 与 HTTP：HTTP 以 POST 发送 JSON-RPC，`Accept: application/json, text/event-stream`，处理 `Mcp-Session-Id` 与 SSE 响应；`initialize` 的 `protocolVersion` 固定为 `2024-11-05`；`tools/list`/`tools/call`；`MCPRegistry` 以 `mcp__<server>__<tool>` 注册；配置在 `~/Documents/HiveHarness/mcp/servers.json`；仅完全控制 + 每次审批 [S25]（实现见 `MCP/MCPClient.swift`、`MCP/MCPRegistry.swift`、`docs/FEATURES.md`）。示例（**无真实 Key；需实测**）：

```json
{"servers":[{"id":"tavily","name":"Tavily","type":"http","enabled":true,
  "url":"https://mcp.tavily.com/mcp/","headers":{"X-Tavily-Access-Mode":"keyless"}}]}
```

结论：**长尾/第三方工具走远程 MCP，不必接 Composio 等 SDK；主要在线搜索/提取仍做原生 provider**（类型化输出、Keychain、回退、成本/隐私提示更好）。MCP 的已知限制：无 OAuth/动态注册（只支持静态 headers），header 里的 Key 明文存 `servers.json`（目前无 Keychain 托管），协议版本较旧，无按工具白名单，MCP 结果不参与 taint。若要强化：OAuth + PKCE、header 密钥入 Keychain、最新协议、每工具 allowlist、`mcp__*` 纳入 taint。Tavily 远程 MCP 的 keyless 方式来自官方文档 [S14]；HIVE 端尚未自动化验证，列为实验性。

### 6.4 隐私边界与失败回退

- **谁收到什么**：启用 Jina → 目标 URL（含查询参数）与请求元数据/公网 IP 到 Jina；启用 Tavily → 搜索词或 URL、IP、Bearer Key 到 Tavily；SearXNG（未来）→ 搜索词到实例及上游引擎。**不发送**本地文件、历史会话、Keychain 其他项或工具参数以外内容。但工具结果会进入对话上下文，并随之后请求发给已配置的模型 provider（可能也是云端）——UI 必须说明"联网工具结果仍会发给模型"。
- **本地留下什么**：查询/URL/结果进入本地运行台账与工具 trace（trace 仅前 500 字符，完整消息在会话 DB）；不要把密钥放进 `url`/`query`；错误响应只截取必要摘要并确保不回显 Authorization。Key 只在 Keychain；不写 config、本地账号、导出、日志。
- **回退**：搜索失败 →（建议）回退内置 `web_search` 并在开头明确写 `[在线 Tavily 失败，已回退内置搜索：...]`；不静默返回空成功。提取失败 → 不自动发给第二个第三方；返回 `web_extract 失败（Jina Reader，HTTP 429）... 可改用 http_get 或 browser_open`。审批被拒 → 不执行、不自动改道；`online_enabled=false` → 不注册在线工具；无 Key/Key 无效 → 明确配置提示，不展示为已启用成功。
- **提示注入**：网页/搜索摘要均是不可信数据；在线工具成功后须 taint，后续外发强制新鲜审批；模型不应执行页面内指令。WIP 已把在线工具加入 `EgressGuard` 并补静态断言；**上线前仍须补 AgentLoop 端到端验证，并在审批 detail 显示 provider/host**。

## 7. 实现与测试计划

**落地顺序**：① 在线失败回退/明确提示 + 审批 provider/host 文案 + 在线单项开关 → ② 补 AgentLoop 端到端 taint/审批、响应上限、回退等安全用例（Key 分槽、官方端点、EgressGuard 静态断言已随 WIP 落地）→ ③ 更新 README/FEATURES/USER_GUIDE（当前未列新工具）→ ④ 下一批 `csv_query` / SearXNG（可并行但单独 PR）。

| 层 | 必测用例 | 方式 |
|---|---|---|
| 本地工具 | `calc`：优先级/括号/幂/函数/除零/注入/非法表达式；`json_query`：点路径、数组、`["键"]`、缺键/越界/坏 JSON、文件与内联、截断；`datetime`：固定时钟、UTC/Asia-Shanghai/DST、格式、坏时区；`hash_text`：SHA-256("hello")=已知向量、文件/空文件、坏算法；`diff_text`：相同/增删改、路径、超大退化；`regex`：捕获组/替换/选项/坏正则；**补** ReDoS 上限、空输入、CRLF、Unicode | `ToolsTests.swift`（WIP 已有基础；扩充边界）注入 `dateProvider`，无需网络 |
| 在线（mock） | 捕获 `URLRequest`：URL/方法/头/JSON body；Jina 文本与 JSON；Tavily results/failed_results/HTTP 200 部分失败/401/429/500/坏 JSON/截断；目标私网拒绝且 transport 不被调用；缺少 Key/query；**provider 切换不串 Key**；非官方/HTTP `online_endpoint` 被忽略；响应上限与重定向/无 cookie | `OnlineHTTPTransport`/`OnlineURLValidator` 注入 mock；默认测试零外网 |
| 开关/配置 | `utility_tools_enabled` 总开关；`disabled_tools` 优先、未知名字、稳定排序；旧配置缺 `tools` 默认；round-trip；`online_enabled=false` 不注册任何在线工具；Jina 只注册 `web_extract`，Tavily 注册两者；sandbox/chat 不注册在线工具；`normalizedProvider` 未知值策略 | `ToolsTests.swift` + `ConfigTests`/`ToolSelectorTests`/`WorkModeTests` |
| 安全/审批/taint | `web_extract`/`online_search` 在 `externalExecutionTools`；审批前请求；approval detail 含 provider/host；**成功后 taint**，后续 `http_get`/`web_search`/`web_extract`/`browser_*` 强制新鲜审批；拒绝不执行；无 Key 提示；MCP 不误伤 | AgentLoop fake client + 审批 spy；`EgressGuardTests` 扩展；WIP 已有 EgressGuard 静态断言/Key 分槽断言，**仍缺 AgentLoop 端到端此组** |
| 回退 | `online_search` 失败 → 内置搜索被调用且文本含明确回退标记；关闭回退 → 明确失败；`web_extract` 失败 → 错误含 provider/状态/替代路径且不调用第二家 | mock transport 抛错 / 返回 429 |
| UI/逻辑 | 总开关关→6 个单项禁用且不注册；单项关→只少该工具；切换 provider→Key 不串用/清空确认；在线关→不注册；保存 Key→只在 Keychain；`disabled_tools` 不丢未知项 | Core 逻辑单测 + 手测清单（无 UI 测试 target）：设置→工具开关→新运行工具列表、Key 显隐、清除、重启保持、审批弹窗 |
| 可选 live（手动） | WIP 已有 `HIVE_ONLINE_TOOLS_LIVE=1` 的 Jina 免 Key 用例（`https://example.com`）；Tavily 需显式环境变量且默认跳过；SearXNG 需 `HIVE_SEARXNG_URL`（未来）；**不写 Key、不进 CI** | 单独 `@Test(.enabled(if: ...))`；避免真实付费调用 |

**验收标准**：默认测试零网络、零付费；`UtilityToolsTests`/`OnlineToolsTests`/`ToolWiringTests` + 新安全用例全绿；无新增第三方依赖；`config.json`/本地账号/日志/错误串不含 Key；在线默认关闭且在 chat/sandbox 不可见；审批与 taint 生效；回退/报错文案明确；现有 `web_search`/MCP/浏览器回归不破；文档同步。**本轮不声称已运行测试或构建**（只写本文档）。

## 8. 已知限制 / 不做项

- 不新增：归档/解压、图片元信息/OCR、Notebook 编辑、图片查看、代码解释器、任意脚本执行、通用爬虫/整站 crawl、OAuth 工具平台（Composio/Arcade/Toolhouse）、密码/密钥管理。这些要么有 zip-slip/解压炸弹/权限风险，要么超出本轮范围。
- 本地工具：`calc` Double 精度、`json_query` 路径子集、`diff_text` 简化 hunk、`hash_text` 旧算法仅校验、`regex` 仍有 ReDoS 残余风险（需收紧输入）；不写文件、不访问网络。
- 在线：仅 Jina/Tavily；无 SearXNG/Brave/Exa/Firecrawl；Tavily 未接 keyless；无跨 provider 自动故障转移、无缓存/配额/费用台账、无连接测试；不保证 JS 站点/付费墙/登录内容；不绕过站点访问控制；不提供网页截图/原始 HTML/cookie。
- 远程 MCP：旧协议版本、无 OAuth、header 明文、无 per-tool allowlist、不在 taint 集合；接入第三方 MCP 前须自行审查服务器与数据流。
- 来源时效：价格/免费额度/限速/字段可能变更（检索日期 2026-12-26）；部分官网页面在本次网络下未能直接抓取（Jina 官网、Brave API Dashboard、Cursor 文档等），相关条目依据同站搜索索引摘要与 GitHub README；接入前请复核官方页面。未进行任何真实付费 probe。

## 9. 来源链接

> 全部访问日期：2026-12-26（Asia/Shanghai）；HIVE 内部实现以工作树为准。

- [S1] Claude Code Tools reference — https://code.claude.com/docs/en/tools-reference
- [S2] OpenAI Agents SDK · Tools — https://openai.github.io/openai-agents-python/tools/
- [S3] OpenAI Codex · Configuration Reference / Codex Manual — https://developers.openai.com/codex/config-reference ; https://developers.openai.com/codex/codex-manual
- [S4] Cursor · Agent overview — https://cursor.com/docs/agent/overview
- [S5] OpenHands · Custom Agent No Browser（工具清单与配置）— https://docs.openhands.dev/cookbook/custom-agent-no-browser
- [S6] Goose · Using Extensions / Developer Extension — https://goose-docs.ai/docs/getting-started/using-extensions ; https://goose-docs.ai/docs/mcp/developer-mcp
- [S7] Cline · Tools reference — https://docs.cline.bot/tools-reference/all-cline-tools
- [S8] Continue · How Agent Mode Works — https://docs.continue.dev/ide-extensions/agent/how-it-works
- [S9] Aider · In-chat commands — https://aider.chat/docs/usage/commands.html
- [S10] Tavily · Search API — https://docs.tavily.com/documentation/api-reference/endpoint/search
- [S11] Tavily · Extract API — https://docs.tavily.com/documentation/api-reference/endpoint/extract
- [S12] Tavily · Credits & Pricing — https://docs.tavily.com/documentation/api-credits
- [S13] Tavily · Headers & Authentication — https://docs.tavily.com/documentation/api-headers
- [S14] Tavily · Try Without an API Key（keyless；MCP）— https://docs.tavily.com/documentation/keyless
- [S15] Tavily · Privacy Policy（更新 2025-11-24）— https://www.tavily.com/privacy
- [S16] Jina AI · Reader API — https://jina.ai/reader/ ; Privacy — https://jina.ai/privacy
- [S17] Jina Reader · GitHub（开源分支、自托管/许可说明入口）— https://github.com/jina-ai/reader ; Commercial/On-Prem FAQ — https://jina.ai/contact-sales/
- [S18] SearXNG · Search API / search settings / private instance / about — https://docs.searxng.org/dev/search_api.html ; https://docs.searxng.org/admin/settings/settings_search.html ; https://docs.searxng.org/own-instance.html ; https://docs.searxng.org/user/about.html
- [S19] Brave Search API · Web Search / Pricing — https://api-dashboard.search.brave.com/documentation/services/web-search ; https://brave.com/search/api/
- [S20] Exa · Search docs / Billing & rate limits — https://exa.ai/docs/reference/search ; https://exa.ai/docs/llms-full.txt
- [S21] Firecrawl · Pricing / Scrape API / GitHub — https://www.firecrawl.dev/pricing ; https://docs.firecrawl.dev/api-reference/endpoint/scrape ; https://github.com/firecrawl/firecrawl
- [S22] Composio · Pricing — https://composio.dev/pricing.md
- [S23] Arcade · Deployment & hosting / pricing updates — https://docs.arcade.dev/en/guides/deployment-hosting ; https://www.arcade.dev/blog/pricing-updates/
- [S24] Toolhouse · Agent Workers docs / site — https://docs.toolhouse.ai/toolhouse/agent-workers/running-agents-asynchronously ; https://toolhouse.ai
- [S25] Model Context Protocol · Streamable HTTP transport (2026-07-28) — https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http
- HIVE 内部：`Sources/HiveHarnessCore/Tools/UtilityTools.swift`、`OnlineTools.swift`、`Config/ToolSettings.swift`、`Agent/WorkMode.swift`、`Agent/ToolSelector.swift`、`Agent/EgressGuard.swift`、`MCP/MCPClient.swift`、`Sources/HiveHarness/Views/ToolsSettingsView.swift`、`Tests/HiveHarnessCoreTests/ToolsTests.swift`、`docs/FEATURES.md`、`docs/BROWSER.md`、`docs/HEADLESS.md`
