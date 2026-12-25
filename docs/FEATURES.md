# HIVE's Harness 功能矩阵

> 适用版本：**v0.1.0-beta.1**（首个公开测试版）
> 基线：M1「可信编码闭环」N1–N5、M2「自动化与可观测」N6–N12 已交付；后续增强 UX-1、OBS-1、COST-2 已完成。
> 全量测试基线：`408 tests in 83 suites passed`。
> 本文承接 [README](../README.md)，给出完整能力清单与边界说明；配置细节、设计与验收记录见各模块文档及文末[文档索引](#15-文档索引)。若与代码或验收记录不一致，以仓库当前实现与测试为准。

**状态说明**

- **已完成**：已实现，有自动化测试和/或验收记录，可直接使用。
- **默认关闭**：已实现，但需显式开启全局开关与/或工作区配置后才生效。
- **规划 / 未做**：尚未实现，仅出现在路线图或限制说明中，不应视作现有能力。

## 当前基线

| 里程碑 | 范围 | 状态 |
|---|---|---|
| M1 可信编码闭环 | N1 命令沙箱、N2 项目规则、N3 文件级 Checkpoint、N4 Git/PR、N5 安全收尾 | 已完成 |
| M2 自动化与可观测 | N6 Hooks/Automations、N7 仓库地图/诊断、N8 受控浏览器、N9 CLI/Headless、N10 成本 Governor/Eval 2.0、N11 产物台账/供应链、N12 worktree 团队与团队面板 | 已完成 |
| 后续增强 | UX-1 任务入口 / popover 看板、OBS-1 trace 导出与成本 CI 门禁、COST-2 超限自动切换 / 降级 | 已完成 |
| 发布 | 首个公开测试版 v0.1.0-beta.1；预构建包 `HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip`（macOS 14+ · Apple Silicon arm64） | Beta |

## 1. 对话与交互

| 能力 | 说明 | 状态 |
|---|---|---|
| 流式对话 | SSE 流式输出；多会话、消息分支、撤销、工具调用轨迹；切换会话自动恢复对应上下文与用量。 | 已完成 |
| 消息渲染 | 标题、段落、列表、引用、代码块、分隔线、管道表格；代码块带语言标签与一键复制；表格横向滚动；用户气泡右对齐。 | 已完成 |
| 对话附件 | 回形针上传（最多 12 个、单个 30 MB），复制到工作区 `uploads/`；玻璃胶囊附件卡片，可逐个移除；发送后保留附件卡片；Agent 通过 `read_file` 读取。 | 已完成 |
| 推理强度 | 5 档：关闭 / 低 / 中 / 高 / 极高。DeepSeek 发送 `thinking {type}` 与 `reasoning_effort`；工具调用轮次回传 `reasoning_content`；OpenAI 兼容模型的 `max` 发送 high。 | 已完成 |
| 对话轮次轨 | 消息区左侧短横线缩略轨；悬停显示右侧摘要卡；点击跳转并高亮该轮；上滑超过 160 pt 出现「回到最新对话」。 | 已完成 |
| 会话管理 | 重命名（持久化，不被自动标题覆盖）、归档 / 恢复、删除（二次确认，同时清理聊天、任务计划、上下文与运行记录）；归档或删除当前会话时自动切换；空白会话只在发送首条消息后落库。 | 已完成 |
| 空状态与输入 | 四张引导卡点击后填入输入框而不直接发送；提问卡内联在输入区上方，不弹模态框；附件 / 权限 / 模型 / 上下文控件集中在底部输入行。 | 已完成 |
| 用量状态条 | Prompt / Completion / 总 token、缓存命中数与命中率、模型轮数、运行次数、工具调用次数、平均每次 token；可查看明细、复制统计、清零当前会话；按会话持久化。 | 已完成 |
| 内置帮助 | 设置 → 帮助：左侧分组索引 + 搜索，内嵌设置、操作与常见故障说明；完整文档另见 [USER_GUIDE.md](USER_GUIDE.md)。 | 已完成 |

### 1.1 主动澄清（ask_user）

- 当关键信息缺失且不同选择会显著改变方案时，Agent 调用 `ask_user` **真正暂停工具循环**；答案作为工具结果回填，影响后续计划。
- 一次可提交 2–4 个问题：支持上一步 / 下一步，选择与自由补充逐题保留；带弹簧与推入 / 推出过渡、进度点。
- 先推断再问：系统提示要求先从上下文 / 记忆 / 工具结果推断，能确定就不问。
- 偏好三档：设置 → Agent 可选「关闭 / 平衡（2 问）/ 积极（4 问）」；每轮问题预算受偏好限制，重复问题会被 gate 拦截。
- 选项可标 `recommended`，用户始终可写自己的答案；跳过时要求模型采用最保守、可逆的默认方案并说明假设。
- 问题与回答写入运行日志的 `question` / `answer` 事件，运行日志可回看问答。
- 网关请求没有 UI 通道，不暴露 `ask_user`，避免外部调用永久挂起。

### 1.2 AI 用量与计费口径

- 缓存字段兼容 OpenAI `usage.prompt_tokens_details.cached_tokens` 与 DeepSeek `usage.prompt_cache_hit_tokens`；流式请求使用 `stream_options.include_usage`。
- 统计按会话保存在 SQLite `kv_store` 的 `usage.<thread_id>`，切换会话自动加载；模型未返回 usage 时使用本地估算兜底。
- 上下文圆环优先使用模型返回的真实 prompt token（上次请求）；提供商未返回 usage 时才显示本地估算；明细同时列出两者。
- 模型未返回 usage、或缓存字段缺失时，统计均标注为估算口径，不作为账单依据。

## 2. 界面、外观与设置

| 能力 | 说明 | 状态 |
|---|---|---|
| 品牌与窗口 | 隐藏原生标题栏，红绿灯直接覆盖侧栏玻璃；`HIVE'S HARNESS` 字标；暖琥珀六边形标识、柔和径向光、玻璃卡片与低对比 hairline。图标与品牌规范见 [DESIGN_ICON.md](DESIGN_ICON.md)。 | 已完成 |
| 液态玻璃 | 覆盖侧栏、标题栏、消息气泡、输入区、用量栏、卡片、附件与空状态；强度 0–100% 无级滑动（默认 55%），实时预览；macOS 26+ 使用 Apple Liquid Glass，旧系统回退为材质 + 高光 + 边缘折射；深色模式自动降低高光；正文保持不透明。 | 已完成 |
| 主题 | 跟随系统 / 浅色 / 深色；设置 → 外观可「恢复默认外观」。 | 已完成 |
| 侧栏 | 品牌 / 工作区 / 会话 / 功能分组；可折叠为 64 pt 图标栏；拖动右边缘调整宽度 200–360 pt 并自动保存。 | 已完成 |
| 设置中心 | 19 个页面，侧栏分「常用」（12 项，含工具/本地账号）与「开发者选项」（7 项，默认折叠；见 2.1）。 | 已完成 |
| 帮助文档 | 软件内精简帮助 + 内置双语 HTML 完整帮助（`docs/help/{en,zh}/index.html`，离线）；帮助入口 + 选项旁 `?` 定位 anchor；GitHub Pages 同步。 | 已完成 |
| 中英切换 | 默认 English；引导内可选 English/中文；设置→外观语言切换（即时生效、不重启）；**全部 App 界面双语**（全部设置页/主题/安全模式/模型切换/审批/任务看板/菜单/占位符/错误提示/帮助落地页）；模型指令型内置人格正文、第三方目录数据、用户/模型内容除外。 | 已完成（界面文案） |
| 产物预览 | 消息下方产物卡片；顶部「预览」可弹出当前会话产物菜单或选择本地文件；HTML 用 WKWebView，PDF / Office / 图片用 QuickLook，文本 / 代码用内置查看器；可在 设置 → 产物 为各类型选择右侧边栏 / 独立窗口 / 系统默认应用。 | 已完成 |
| 代码变更浮窗 | `write_file` / `edit_file` 后底部显示 `N 个文件 +X −Y`；悬停打开行级 diff；点击固定或关闭。 | 已完成 |
| 对话产物入口 | 顶部预览按钮、消息产物卡、右侧产物栏均复用同一预览实现。 | 已完成 |

### 2.1 设置侧栏：常用 / 开发者选项

- **常用**（12 项）：外观、模型、Agent、工具、人格、本地账号、成本、团队、产物、记忆、帮助、关于。
- **开发者选项**（7 项，**默认折叠**；点击标题展开，副标题「高级能力，默认收起 · 点击展开」）：规则、自动化、产物台账、供应链、MCP、技能、网关。
- 分组只影响展示顺序与归属，`Section.allCases` 仍为 19 个页面；侧栏放在滚动容器中，较小窗口高度下也能访问全部页面。
- 高风险能力的开关位于对应页面：模型/API Key、Agent（工作模式、Hooks、Automations、受控浏览器、自动诊断等）、成本（预算保护）、自动化、网关等。

## 3. 人格、模型与推理

### 3.1 内置人格

| id | 人格 | 用途 |
|---|---|---|
| `assistant` | HIVE | 通用助手（默认） |
| `engineer` | 工程师 | 实现、调试、审查与验证 |
| `researcher` | 研究员 | 技术调研与证据分析 |
| `writer` | 写作助手 | 结构、语气与编辑 |
| `analyst` | 数据分析师 | 数据口径、指标与结论 |
| `planner` | 项目规划师 | 目标拆解、里程碑与风险 |
| `tutor` | 学习导师 | 分步讲解与理解检查 |

- 内置人格不可删除；编辑后保存为用户覆盖版本，可随时「恢复默认」；自定义人格可新建、编辑、删除。
- 用户覆盖与自定义人格位于 `~/Documents/HiveHarness/personas/<id>.json`；内置模板随 App 资源打包。
- 系统提示词由「模板 + 行为规则 + 回复风格 + 行为规划」组成；模型可在聊天底部或设置中随时切换。

### 3.2 多提供商与 API 协议

- 多提供商、模型组回退、Keychain API Key、模型管理 UI；聊天底部模型面板列出所有可用模型（本地零 Key + 已配置 Key 的云模型），选择任意模型即设为首选并刷新上下文窗口。
- Provider 支持三种协议（设置 → 模型 → 提供商 → API 协议）：

| 格式 | 端点 | 适用与说明 |
|---|---|---|
| `Chat Completions` | `/chat/completions` | 默认；OpenAI 兼容 / DeepSeek 官方 / 大多数中转 |
| `Responses` | `/responses` | OpenAI Responses / Codex 风格；无状态，每次回传完整 input；流式结束为 `response.completed`，无 `data: [DONE]`；reasoning / function_call / cached token 映射到统一结构 |
| `Anthropic Messages` | `/v1/messages` | Anthropic / Claude Code 生态；使用 `x-api-key`、顶层 `system`、`tool_use` / `tool_result` 内容块 |

- 旧配置缺少协议字段时默认回落 Chat Completions；DeepSeek 填 `https://api.deepseek.com` 时自动补 `/anthropic`，自定义代理需填写完整 base URL；Ollama 只支持 Chat Completions，协议选择会被忽略。

### 3.3 本地模型（Ollama）

| 能力 | 说明 | 状态 |
|---|---|---|
| 自动发现 | 默认地址 `http://127.0.0.1:11434`，调用 `/api/tags` 与 `/api/show` 发现模型；展示参数量、量化、serving 上下文、工具 / 视觉 / 思考能力。 | 已完成 |
| 一键接入 | 「接入并设为首选」创建或复用 Ollama 提供商，写入模型并置于 Agent 回退链首位；无需 API Key。 | 已完成 |
| 本地 / 云同面板 | 支持自定义 localhost 端口，也兼容 rec 网关 `http://127.0.0.1:11500/v1` 的 OpenAI 兼容端点（provider Key 作为 Bearer token）。 | 已完成 |
| 真实本机 smoke | `HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests`（默认跳过，需要本机 Ollama 与模型）。 | 已完成 |

### 3.4 上下文自适应与推理强度

- 模型名变更时自动匹配已知上下文窗口；`deepseek-flash` / `deepseek-v4` 为 **100,000,000 tokens**；可关闭「自动上下文」后手动覆盖。
- 上下文圆环、可用预算与压缩阈值都使用该窗口；100M 下极小占用显示为 `<0.1%`；未知模型保留当前窗口并可手动填写。
- 推理强度 5 档的请求行为：DeepSeek 发送 `thinking {type}` 与 `reasoning_effort`；工具调用轮回传 `reasoning_content`，避免带 tools 时 400；DeepSeek 的 `medium` 由服务端映射为 high、`max` 发送 `max`；OpenAI 兼容模型 `max` 发送 high。
- 滑杆为能量轨道样式，档位节点与文字坐标对齐；档位越高，喷溅与彗尾越强。该视觉效果不影响请求语义。

### 3.5 缓存优化

- 系统提示拆为**稳定前缀**（人格 / 模式 / 工具规则）与**动态上下文**（记忆 / 计划 / 技能索引 / 规则 / 仓库地图等）。
- 动态上下文插在当前用户消息之前，稳定系统提示与更早历史可作为可复用前缀。
- 工具选择基于整段用户历史，避免每轮工具列表变化导致前缀缓存失效。
- 兼容 DeepSeek `prompt_cache_hit_tokens` / `prompt_cache_miss_tokens` 与 OpenAI `cached_tokens`；用量栏缓存百分比只显示一个 `%`。

## 4. 工具、工作模式与审批

### 4.1 内置工具

| 分类 | 工具 | 说明 |
|---|---|---|
| 文件与检索 | `read_file`、`write_file`、`edit_file`、`list_dir`、`glob`、`grep` | 精确 old/new 编辑；支持工作区外读取（按模式约束）；`glob` / `grep` 负责模式查找与正则搜索 |
| 命令执行 | `run_command`、`shell`、`run_local_agent` | `run_command`：策略白名单 + Seatbelt；`shell`：完全控制 + 审批的任意 shell；`run_local_agent`：调用本机已安装的 Agent CLI（opencode / hermes / codex / claude / openclaw / astrbot） |
| 联网 | `http_get`、`web_search` | `http_get` 仅完全控制 + 审批，支持 GET/POST/PUT/PATCH/DELETE、headers、body；`web_search` 搜索公开网页；安全边界见 5.5 |
| 文档 | `read_pdf`、`office_read`、`office_create`、`office_export_pdf` | PDF 按页提取文本；Word / Excel / PowerPoint 读取、创建与导出 PDF（需本机安装 Microsoft Office 16+，仅完全控制 + 审批） |
| 计划与记忆 | `todowrite`、`todoread`、`search_memory`、`add_memory` | 预测任务面板、Memory v2 检索与写入 |
| 技能与插件 | `list_skills`、`run_skill`、`create_plugin` | 技能索引 / 执行、声明式插件创建 |
| 子代理 | `run_subagent`、`run_subagent_cluster`、`spawn_background_task` | 单子代理、2–4 并行只读集群、后台长任务 |
| 代码理解 | `repo_map`、`symbol_search`、`diagnostics` | 仓库地图 / 符号定位、SourceKit-LSP 诊断 |
| Git | `git_workflow` | status / diff / branches / review，branch / stage / commit / worktree / push / pr |
| 浏览器 | `browser_open`、`browser_interact` | 受控 Chrome headless；仅完全控制；见 8.9 与 [BROWSER.md](BROWSER.md) |
| 澄清 | `ask_user` | 见 1.1 |
| MCP | `mcp__<server>__<tool>` | 启用服务器动态注册；仅完全控制 + 审批 |

`create_plugin` 写入声明式插件目录；HIVE 不执行插件中的 TypeScript / handler / hooks / commands。

- **Office**：`office_read` 读取 docx 文本、xlsx 首个工作表 CSV、pptx 幻灯片文本；`office_create` 支持 docx（`text`）、xlsx（`rows` 二维数组）、pptx（`slides [{title, body}]`）；`office_export_pdf` 导出 PDF。需本机安装 Microsoft Word / Excel / PowerPoint（16+）；仅完全控制模式 + 审批；首次使用会请求 macOS 自动化权限；文件作为产物回到聊天并可预览。

### 4.2 工作模式边界

| 模式 | 可用范围 |
|---|---|
| **对话**（chat） | 只读文件、列出目录、`glob` / `grep`、PDF；记忆、任务计划、技能、提问、子代理、仓库地图 / 符号、诊断。不写工作区文件、不执行外部命令。 |
| **安全**（sandbox） | 在对话能力基础上增加工作区内 `write_file` / `edit_file` / `create_plugin`；`run_command` 走 `.hive/policy.json` + Seatbelt（默认禁网）；`git_workflow` 变更与远端操作需审批；不暴露 `shell`、`http_get`、Office、浏览器、MCP 等外部执行。 |
| **完全控制**（full） | 全部工具。外部写入与外部执行（`shell`、`http_get`、`web_search`、`office_*`、`browser_*`、MCP、`run_local_agent` 等）需审批；`run_command` 与 `git_workflow` 仍受策略与审批约束。 |

- 默认工作模式为**安全（sandbox）**；旧配置缺失时也回落 sandbox。
- 审批租约按 subject 复用，切换工作模式、会话或重启 App 后失效。
- `hive run` / `hive serve` / Eval 等非交互入口一律拒绝审批类工具，且不提供 `full` 模式。
- 读取类工具在三种模式下都允许读取工作区外路径（由 `FileAccessPolicy` 约束）；写入工作区外仅完全控制模式且需审批。

### 4.3 审批与租约

- 底部权限菜单切换对话 / 安全 / 完全控制；需要时展示内联审批 UI。
- 审批租约 10 分钟，按「工具 + 目标」限定（例如 `shell:git status`、`http_get:GET:example.com`、工作区外路径、本地 Agent）。
- 切换模式、会话或重启 App 后租约失效；`forcePrompt=true` 的请求永不复用租约（受控浏览器动作、读取不可信网页后的联网请求等）。
- 每次审批写入运行台账的 `approval` 事件（含 decision、subject、taint / policy metadata）；`hook:<id>`、`git_workflow` 等有独立 subject。
- 审批处理器缺失（headless / serve / Eval / 团队）时，所有审批类工具直接拒绝；`hive run --approval prompt` 仅在 TTY 中逐次询问。

### 4.4 工具调度

- **按问题选工具**：`ToolSelector` 基于关键词暴露相关工具（天气 → `http_get`、插件 / 调研 / CLI 等各自启用）；无匹配时回退全部工具，避免误伤。
- **多工具调用**：一次模型响应可返回多个工具调用，全部执行后继续对话。
- **默认 12 轮**：设置 → Agent 可调整（上限 40）；旧配置中的 6 自动迁移为 12。
- **轮次上限自动总结**：达到上限后追加一次无工具模型调用，输出已完成 / 剩余工作。
- 同一种工具多次调用在界面中聚合显示（如 `http_get ×4` 只算 1 个工具）。

## 5. 工作区可信执行（M1：N1–N5）

### 5.1 工作区命令沙箱与策略引擎（N1）

| 能力 | 说明 | 状态 |
|---|---|---|
| 策略文件 `.hive/policy.json` | `allowCommands`、`denyCommands`、`allowNetwork`（默认 false）、`defaultTimeoutSeconds`（默认 60）、`maxTimeoutSeconds`（默认 300）；缺省字段回填默认值；JSON 无效 / 版本不支持时 fail-closed。 | 已完成 |
| 命令匹配 | `allow` 按完整命令或「前缀 + 空格」匹配，不做子串匹配；**deny 优先于 allow**；不在允许 / 拒绝列表的命令需要审批。 | 已完成 |
| 默认允许集 | 常见测试 / 构建 / 只读检查：`swift build/test/package`、`xcodebuild build/test`、npm / pnpm / yarn / bun、pytest、cargo、go、make、deno、dotnet；`git status/diff/log/show/branch/rev-parse`、`ls/pwd/rg/grep/cat/head/tail/wc/file/echo/printf` 等。 | 已完成 |
| 默认拒绝集 | 删除 / 提权 / 网络 / 发布等高风险命令，如 `rm`、`sudo`、`curl`、`wget`、`ssh`、`git push/commit/reset/checkout/merge`、`npm publish`、包安装、`brew` 等。 | 已完成 |
| 单一简单命令 | 拒绝分号、`&&`、逻辑或、管道、`&`、`>` / `<` 重定向、反引号、`$()` 与换行；需要任意 shell 语义时切到完全控制模式的 `shell`。 | 已完成 |
| Seatbelt 沙箱 | `/usr/bin/sandbox-exec`，默认 `(deny default)`；仅放行进程、必要读取、工作区 / 临时目录 / 构建缓存写入；默认禁网；环境变量清洗（不继承 API Key 等）；拒绝 `~/.ssh`、`~/.aws`、`~/.gnupg`、`~/.dsh`、`~/.kube`、`~/.netrc`、`~/.git-credentials`、`~/Library/Keychains` 等凭据 / 隐私路径读取。 | 已完成 |
| SwiftPM 兼容 | `swift test/build/package/run` 自动追加 `--disable-sandbox`（外层已是 Seatbelt），结果 header 标注 `SwiftPM inner sandbox disabled`。 | 已完成 |
| 返回与审计 | 结构化结果：exit、sandbox、network、policy、耗时；stdout / stderr 各截 32k、总 48k；非零退出或超时标记工具失败；审批与 `tool` / `approval` 事件进入运行台账；超时 SIGTERM + SIGKILL。 | 已完成 |
| 真实验收 | `HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests`：临时 Swift 包在默认策略下经 Seatbelt 执行 `swift test` 通过，网络拒绝。 | 已完成 |

**已知边界**：仅 macOS Seatbelt；只支持单一简单命令；文件元数据探测可能仍可见部分路径存在性；`$TMPDIR`、`~/Library/Caches`、`~/Library/Developer` 等构建缓存可写；工作区内的 `.hive/policy.json` 属于信任边界（恶意仓库可改 allow 列表，但 deny 与 Seatbelt 边界不依赖白名单内容）；没有 Linux / 容器执行后端。详见 [COMMAND_SANDBOX.md](COMMAND_SANDBOX.md)、[policy.example.json](policy.example.json)。

### 5.2 项目规则层级（N2）

| 能力 | 说明 | 状态 |
|---|---|---|
| 规则来源与优先级 | 自动发现并只读加载 `.hive/rules/**/*.md`、`HIVE.md`、`AGENTS.md`、`CLAUDE.md`；目录越深优先级越高；同目录优先级：`.hive/rules` > `HIVE.md` > `AGENTS.md` > `CLAUDE.md`。 | 已完成 |
| 安全与跳过 | 不执行规则内容；不跟随 symlink；忽略 `.git`、`.build`、`node_modules`、`vendor`、`dist`、`build`、`target` 等目录；工作区外 symlink 规则忽略。 | 已完成 |
| 预算 | 单文件 ≤12,000 字符、最多 24 条、总 ≤32,000 字符；超预算优先保留高优先级规则，被省略条数可见。 | 已完成 |
| 上下文与账单 | 每轮开始时加载并插入 `[项目规则]` 动态上下文；Context Bill 新增 `rules` 分项（条数 / token / 来源预览）。 | 已完成 |
| 设置与开关 | `projectRulesEnabled` 默认开启；设置 → 开发者选项 → 规则 可查看、重新扫描、启用 / 禁用。 | 已完成 |

**已知边界**：加载全部符合规则的目录，不做按目标文件裁剪；规则冲突依赖模型按优先级理解，没有静态合并 / 冲突检测；不支持 `@import`；规则文件来自工作区，属于信任边界。详见 [PROJECT_RULES.md](PROJECT_RULES.md)。

### 5.3 文件级 Checkpoint / Rewind（N3）

| 能力 | 说明 | 状态 |
|---|---|---|
| 每轮快照 | run 开始时扫描工作区文本文件、写入内容寻址 before blob；结束时比较 hash，记录 added / modified / deleted；独立于 Git，非 Git 工作区可用；覆盖 write / edit / shell / run_command 造成的文本改动。 | 已完成 |
| 存储 | `~/Library/Application Support/HiveHarness/checkpoints/` 下 `manifests/<runID>.json` 与 `blobs/<sha256>`；blob 自动去重。 | 已完成 |
| 审查与恢复 | 运行日志 → 选中 run →「文件 N」页签查看行级 diff；支持「恢复此文件」「恢复整轮」；added 删除、modified 写回 before、deleted 重建。 | 已完成 |
| 冲突保护 | 默认校验当前 hash；本轮之后又被修改的文件会以 `restoreConflict` 拒绝恢复；确认框可显式强制覆盖；整轮恢复先预检所有条目，有冲突则不写任何文件。 | 已完成 |
| 保留与 GC | `checkpointRetentionLimit` 默认保留最近 100 轮；finalize 后自动清理旧 manifest 与无引用 blob。 | 已完成 |
| 范围限制 | 仅 UTF-8 文本；单文件 ≤1,000,000 字节；最多 3,000 文件、总字符 ≤8,000,000；跳过隐藏文件、构建 / 依赖目录、symlink 与二进制；超限 `truncated=true` 并禁用整轮恢复。 | 已完成 |

**已知边界**：二进制 / Office 文件不纳入快照；应用被强杀时可能来不及 finalize；恢复不回写运行台账；当前仅按 run 查看，无独立 checkpoint 列表 / 清理 UI；每轮全量扫描文本（已设上限）。详见 [FILE_CHECKPOINTS.md](FILE_CHECKPOINTS.md)。

### 5.4 Git / PR 工作流（N4）

| 能力 | 说明 | 状态 |
|---|---|---|
| 只读操作 | `status`、`diff`（含 staged）、`branches`、`review`（分支、状态、diff stat、提交前检查）免审批。 | 已完成 |
| 本地变更 | `branch` 创建 / 切换、`stage`、`commit`、`worktree` 需审批；校验分支名、路径、remote 等参数。 | 已完成 |
| 远端与 PR | `push` 为非强制推送；`pr` 调用本机 `gh` 创建 PR；两者始终需要明确审批；PR 不自动 push，需先推送 head 分支并完成 `gh auth login`。 | 已完成 |
| 安全承诺 | 从不 force push；不自动提交、不自动推送；Git 命令由宿主进程执行（不在 Seatbelt 内），所有写操作与远端操作强制审批。 | 已完成 |
| 工具与 UI | 模型可调用 `git_workflow`；工作台 →「变更」提供 Git 操作面板（分支 / 提交 / 推送 / PR 确认）；审批与工具结果写入运行台账。 | 已完成 |

**已知边界**：未实现 merge / auto-merge、PR review comments / approve、CI 状态轮询、强推、跨仓库 PR；`review` 是确定性 diff / stat 摘要，不是 LLM 代码评审；`gh` 缺失或未登录会返回可操作错误。详见 [GIT_WORKFLOW.md](GIT_WORKFLOW.md)。

### 5.5 安全收尾（N5）

| 能力 | 说明 | 状态 |
|---|---|---|
| 网关 Token 入 Keychain | Keychain service `com.hiveharness.app`，account `gateway.bearer_token`；旧 `config.gateway.token` 仅作迁移来源；迁移成功清空明文，失败则保留旧值并报错；设置页用 SecureField 草稿提交。 | 已完成 |
| `http_get` DNS pinning | 解析 host 全部地址并校验公网；用 `/usr/bin/curl --resolve host:port:ip` 固定目标 IP，保留原 host 的 Host / SNI / 证书校验；每个重定向目标重新校验并固定（最多 5 跳）；禁用代理；拒绝 URL 内嵌凭据；仅 `http/https`；不用 `--insecure`。 | 已完成 |
| taint 外发守卫 | 同一 run 内 `http_get` / `web_search` 成功返回后标记 tainted；后续联网请求 `forcePrompt=true`，不复用 10 分钟租约；审批 detail / 台账标注 `taint guard`；run 结束清零。 | 已完成 |
| `http_get` 输出约束 | 响应最多展示约 16k 字符；禁止 `Authorization`、`Cookie`、`Host` 等敏感请求头默认外发；拒绝私网、IPv6 绕过、十进制 / 十六进制 IP、重定向到私网等。 | 已完成 |
| 真实验收 | `HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests`：默认 `HTTPGetTool` 经固定 IP 拉取 `https://example.com/` 返回 HTTP 200。 | 已完成 |

**已知边界**：`http_get` 依赖 macOS 自带 `/usr/bin/curl`，不支持需要环境代理的网络；重定向到另一个公网 host 允许（重新校验并固定）；需下载完整响应后再截断；taint 是保守的审批强化，不判断请求是否真的携带网页内容，也不覆盖 full `shell` 的网络外发；只标记成功返回的 `http_get` / `web_search`。详见 [SECURITY_N5.md](SECURITY_N5.md)。

## 6. 上下文、记忆与知识

### 6.1 Memory v2

| 能力 | 说明 | 状态 |
|---|---|---|
| 待复核收件箱 | 自动捕获的长期记忆先进入 pending，不参与检索 / 注入；设置 → 记忆 顶部可采纳或忽略；采纳后变 active 并提升置信度，忽略则删除。 | 已完成 |
| 混合检索 | FTS5 trigram 词法命中 + 字符向量余弦 + 置信度微加权；排序含 30 天半衰期时间衰减与使用次数；`search_memory` 支持 `offset` 分页；FTS 不可用时回退。 | 已完成 |
| 去重与写入 | 同 persona / kind 的规范化正文自动去重；手动添加相同内容可将 pending 提升为 active；手动添加与 `add_memory` 默认 active。 | 已完成 |
| 注入收据 | 记忆 id / 预览 / 检索分 / 置信度 / 来源写入 Context Bill，上下文注入仅读取 active 记忆。 | 已完成 |
| 归档与恢复 | 归档不删除、不参与检索 / 注入，可恢复或彻底删除；30 天未复核的自动记忆在启动时自动归档；管理页搜索框实时过滤三态记忆。 | 已完成 |
| 会话删除级联 | 删除会话时：未复核的自动记忆随之清理；已启用 / 手动 / 归档记忆保留并解除来源会话；重启后不产生孤儿来源。 | 已完成 |

### 6.2 Context Bill

- 展示**最近一次模型请求**的可审计账单：系统提示、长期记忆（条数与前几条内容）、技能索引、预测任务面板、压缩摘要、对话历史、工具结果（工具名 / 条数）、工具定义、消息 / 工具固定开销；另含项目规则与仓库地图分项。
- 分项 token 为本地估算，分项之和与 `estimatedTokens` 对齐；账单随 `SessionContextState` 持久化，缺失账单的旧记录自动兼容。
- 上下文圆环弹层可打开明细；用量条与明细区分真实 usage 与本地估算。
- **已知边界**：当前展示最近一次请求，不是发送前预览；文件内容级来源与本地 / 云路由标注尚未实现。

### 6.3 上下文压缩与缓存

- 按模型上下文窗口计算可用预算；接近上限时生成压缩摘要，动态上下文中携带摘要；`ContextManager` 统一管理请求预算。
- 原始 checkpoint 不再做 40 条硬截断；请求预算由上下文管理器控制。
- 工具调用 / 结果 / reasoning 进入持久 transcript，并在后续轮次可见；失败 / 取消回合的用户消息与部分输出可恢复（另见 9.1）。
- 缓存优化见 3.5；Context Bill 中的分项 token 均为估算，不替代供应商账单。

### 6.4 仓库地图与符号索引（N7a）

| 能力 | 说明 | 状态 |
|---|---|---|
| 增量扫描 | 扫描工作区源码并提取类型 / 函数符号与行号；进程内按 workspace + 文件 SHA-256 增量缓存，未变文件复用。 | 已完成 |
| 支持语言 | Swift、Python、TS / JS、Go、Rust、Java / Kotlin / C#、Ruby / PHP / C / C++；Shell 仅统计文件；启发式正则，不是 AST / LSP。 | 已完成 |
| 上下文注入 | 动态上下文 `[仓库地图]`：语言统计、主要目录、关键符号（类型优先，4000 字符 / 60 符号预算）；Context Bill 新增 `repoMap` 分项。 | 已完成 |
| 只读工具 | `repo_map`、`symbol_search`（按名称 / 路径子串匹配，支持 kind 过滤）；chat / sandbox / full 与网关只读白名单可用。 | 已完成 |
| 扫描边界 | 跳过隐藏 / 构建 / 依赖目录与 symlink；只索引工作区真实路径；单文件 ≤512,000 字节、最多 3,000 文件、深度 ≤12；每文件最多 80 个符号。 | 已完成 |

**已知边界**：启发式正则存在误报 / 漏报；不支持引用查找、调用图或精确作用域；无持久化磁盘缓存（App 重启后重建）；不是语义搜索 / 向量索引。详见 [REPO_INDEX.md](REPO_INDEX.md)。

### 6.5 诊断 / SourceKit-LSP（N7b）

| 能力 | 说明 | 状态 |
|---|---|---|
| SourceKit-LSP | 启动 `/usr/bin/sourcekit-lsp`（stdio JSON-RPC）：initialize → didOpen → publishDiagnostics；行列转 1-based；总超时 20 s；结束 shutdown / exit 并清理进程。 | 已完成 |
| `diagnostics` 工具 | 只读；按工作区相对 `.swift` 路径诊断，省略则诊断已索引的前 8 个 Swift 文件；越界路径 / 非 Swift 拒绝；不加入网关只读白名单。 | 已完成 |
| 自动诊断回填 | `autoDiagnosticsEnabled` 默认开启；工具写入 / 修改 `.swift`（最多前 4 个文件）后自动诊断；结果作为 `[自动诊断]` 消息进入下一轮请求与 transcript；LSP 不可用时静默跳过。 | 已完成 |
| 运行台账 | 诊断写入 `diagnostic` 事件（title / provider / files / errors / warnings / detail）；UI 以 stethoscope 图标标示。 | 已完成 |
| 真实验收 | 真实 SourceKit-LSP：`Bad.swift` → 1 error（`Cannot convert value of type 'String' to specified type 'Int'`）；本机有 `/usr/bin/sourcekit-lsp` 时随测试运行。 | 已完成 |

**已知边界**：仅 Swift；clangd / 命令型诊断（tsc、pyright、ruff 等）与引用查找未接入；每次调用启动独立 LSP，无长驻连接 / 缓存；无 quick fix / code action；自动回填只针对工具写入路径；最多保留 200 条诊断（自动回填 12 条）。详见 [DIAGNOSTICS.md](DIAGNOSTICS.md)。

## 7. 任务、子代理与并行团队

### 7.1 预测任务面板与 UX-1 任务入口

| 能力 | 说明 | 状态 |
|---|---|---|
| 预测任务 | Agent 用 `todowrite` 预测后续步骤，每个任务带 `round`（1 = 本轮、2 = 下一轮、3 = 再下一轮）；支持行内编辑、状态、优先级、轮次、上下移动、删除、全部完成 / 取消、归档。 | 已完成 |
| 用户与 Agent 协作 | 用户运行前可预建计划，运行中也可编辑；`origin=user` 保护，Agent 通过 `expectedRevision` 做 revision 合并；冲突时提供「保留我的 / 采用最新」与内联刷新。 | 已完成 |
| 自动滚动与归档 | 成功结束一回合后 round 2→1、3→2，已完成 / 已取消项归档；失败 / 取消回合不滚动；非流式、流式与 Gateway 共用 AgentLoop 的计划持久化与滚动语义。 | 已完成 |
| UX-1 Header 任务入口 | Header 右侧「任务」按钮始终可用（`checklist` 图标）：存在 `pending` / `inProgress` 任务或运行中时显示 done/total 进度并高亮；无任务 / 全部完成且空闲时仅显示「任务」、不显示进度；不占顶部布局。 | 已完成 |
| Popover 紧凑看板 | 点击「任务」按钮打开 popover 看板，固定 336 pt 宽；1–2 个可见任务自适应高度，3+ 个内部滚动（最大 208 pt）；已取消任务隐藏且不计入进度分母；保留按轮次分组、已归档区、冲突 / 错误提示、全部完成 / 全部取消与添加任务（预计轮次 1–8）。 | 已完成 |
| 行内操作 | 状态图标、优先级菜单、编辑铅笔与「更多」菜单（状态 / 优先级 / 预计轮次 / 上移 / 下移 / 删除）；标题最多两行；保留用户 origin、进行中与高优先级标记。 | 已完成 |
| 策略单测 | `TaskPanelPolicyTests`：可见性（空 / 全完成 / 全取消空闲隐藏；pending / inProgress / 混合显示；全完成但 busy 显示）、尺寸与滚动阈值、焦点规则、`visibleItems` 隐藏已取消项。 | 已完成 |

**已知边界**：任务入口固定在 Header，popover 不可拖拽或停靠；无真正拖拽排序（同轮使用上移 / 下移）；去掉了常驻 rev / 轮次统计（数据仍在存储与团队面板中）；SwiftUI 视图无自动化 UI 测试。详见 [TASK_PANEL_UX.md](TASK_PANEL_UX.md)。

### 7.2 子代理与后台任务

| 能力 | 说明 | 状态 |
|---|---|---|
| 单子代理 `run_subagent` | 启动只读子代理（独立线程 / 上下文），等待结果后由主 Agent 汇总；不递归创建子代理，无外部执行权限。 | 已完成 |
| 并行集群 `run_subagent_cluster` | 2–4 个子代理并行运行，适合多视角审查 / 并行调研；只读隔离上下文。 | 已完成 |
| 后台任务 `spawn_background_task` | 立即返回任务 id；侧边栏「后台任务」查看状态、结果、取消；任务持久化到本机 SQLite。 | 已完成 |
| 中断与重试 | 重启后未完成任务标记为「已中断」，可手动重试，不自动续跑消耗 API；后台任务台账记录尝试次数。 | 已完成 |
| 结果查看 | 后台任务状态、结果与错误在侧边栏「后台任务」面板查看；尝试次数持久化；清理已结束任务。 | 已完成 |

**已知边界**：子代理只读、无外部执行权限；后台任务不自动恢复 / 续跑；结果暂不回填会话 / 产物索引，也不按会话归属；并发费用上限仍属后续增强（见 ROADMAP P0-3 与 14.1）。

### 7.3 worktree 并行 Agent 团队（N12a + N12b）

| 能力 | 说明 | 状态 |
|---|---|---|
| 团队会话 | 一个 `TeamSession` 含 1–8 个任务；每任务独立 git worktree 与分支（`hive/<team>/agent-N` → `.hive/worktrees/<team>/agent-N`）；由独立 sandbox Agent 执行。 | 已完成 |
| 并发与调度 | 并发上限 2–4（配置夹取；CLI 允许 1–4，推荐 2–4）；`pause` 只阻止新任务启动，`resume` 继续 queued，`cancel` 取消排队并尽力取消运行中任务。 | 已完成 |
| 隔离与提交 | 每个 Agent 使用独立 DB 目录（`team-runs/<task-id>`）避免 SQLite 并发冲突；成功后自动在 worktree 提交（`team: <title>`）；不自动合并 / 推送；无审批回调时审批类工具拒绝。 | 已完成 |
| 软预算 | 启动新任务前按价格表估算已花费；达到 `budgetUSD` 后剩余 queued → `skippedBudget`，不中断运行中任务。 | 已完成 |
| 审查与合并 | `TeamMergeService.review`：changed files、ahead commits、`git merge-tree` 冲突预检；`merge` 策略：默认冲突 abort，可选 `preferBranch` / `preferBase`；合并要求 base 分支干净，冲突时 abort 恢复工作区。 | 已完成 |
| 状态持久化 | `teams/<team-id>.json`；CLI：`hive team run / list / review / merge`。 | 已完成 |
| App 团队面板（N12b） | 设置 → 团队：用当前预测任务面板未完成项（最多 4 个）创建团队；目标默认最近一条用户消息；并发 2 / 3 / 4 与软预算可选；每 250 ms 刷新状态。 | 已完成 |
| TaskPlan 回写 | `TeamTaskPlanSync` 按任务标题匹配计划条目：queued / failed / skippedBudget → pending，running → inProgress，completed → completed，cancelled → cancelled；保留用户条目与未匹配项；同步 `plan.running` / `plan.runID`。 | 已完成 |
| 面板操作 | 每任务显示状态 / 分支 / commit / 成本 / 摘要 / 错误与审查信息；暂停 / 恢复 / 取消仅对本 App 进程内启动的团队生效；完成后可查看审查并选择合并策略。 | 已完成 |

**已知边界**：要求当前工作区是 Git 仓库；团队面板从既有未完成任务创建，不自动新建计划条目；创建后不能修改提示词 / 并发 / 预算；每 250 ms 轮询磁盘状态（非事件推送）；关闭 App 后运行中团队不自动恢复；合并后不自动跑测试 / CI，不自动清理 worktree / 分支，不自动 push / PR；成本仅为按价格表估算的 `spentUSD`，未与 App 成本报表聚合；预算为软上限；每 agent 独立 DB，不共享长期会话；冲突仅 abort / prefer 或手工解决，无自动三方合并。详见 [TEAM_WORKTREES.md](TEAM_WORKTREES.md)。

## 8. 自动化、扩展与入口

### 8.1 本地 Hooks（N6a，默认关闭）

- 双重开关：全局 `hooksEnabled`（设置 → Agent，默认 false）+ 工作区 `.hive/hooks.json` 中 `"enabled": true`；一者缺失即不执行，工作区文件无法自行打开全局开关。
- 事件：`run.start`、`run.finish`、`run.error`、`tool.after`、`file.write`、`git.commit`；matcher 支持工具名、工作区相对路径 glob、Git 分支名 glob；最多 32 条。
- 命令由 N1 `run_command` 执行：`.hive/policy.json` 白名单 + Seatbelt + 默认禁网；非白名单需审批；危险命令拒绝；超时 1–600 s；不支持变量插值。
- 每次执行写入 `hook` 运行事件；审批写 `hook:<id>` approval 事件；配置无效 fail-closed 并记录错误，不阻塞 Agent；hook 不递归触发 `tool.after`，输出不进入模型上下文。
- 示例：[hooks.example.json](hooks.example.json)；完整语义与限制：[HOOKS.md](HOOKS.md)。

**已知边界**：无 `notify` / `prompt` 动作、无变量插值、无输出回注；hooks 同步执行，可能拉长 run 时间；不支持 shell 管道 / 重定向 / 串联。

### 8.2 本地 Automations（N6b，默认关闭）

- 双重开关：全局 `automationsEnabled`（设置 → 自动化，默认 false）+ 工作区 `.hive/automations.json` 中 `"enabled": true`；最多 16 条。
- 触发：`schedule`（5 段 cron，本地时区；支持 `*`、列表、范围、步进；周 0 / 7 均为周日）、`file`（工作区相对 glob；首轮建基线后变化触发）、`gitHook`（仅 `post-commit`，监听 `git rev-parse HEAD`，不修改 `.git/hooks`）。
- App 运行期间每 15 秒轮询；同一时刻只运行一个；关闭期间不补跑；支持设置页「立即运行」。
- 固定只读执行：独立 thread `automation_<id>`、chat 模式 + 只读白名单；不能写文件 / 跑 shell / 改 Git；不递归 hooks；不触发技能自进化。
- 每次运行创建 RunRecord，并更新 `automations/state-<workspaceHash>.json`（lastRuns）与 `automations/audit.jsonl`。
- 示例：[automations.example.json](automations.example.json)；完整语义与限制：[AUTOMATIONS.md](AUTOMATIONS.md)。

**已知边界**：仅 App 运行时调度；无后台 daemon / launchd，不补跑错过的 cron；自动化固定只读；cron 日与周同时限制时按 AND 匹配（非标准 OR）；文件监听为 15 秒轮询 + 内容 hash，非 FSEvents；Git 仅监听 HEAD；自动化会话历史累积在同一 thread。

### 8.3 MCP

- 支持 stdio 与 Streamable HTTP；配置位于 `~/Documents/HiveHarness/mcp/servers.json`；支持 `{"servers": [...]}` 与 Claude / VS Code 的 `{"mcpServers": {...}}` 对象格式（`disabled: false` 映射为启用），也支持目录下的单服务器 `*.json`。
- 启用的服务器工具动态注册为 `mcp__<server>__<tool>`；仅完全控制模式可用，且每次调用需审批；不加入网关只读白名单。
- 随插件安装的 MCP 默认停用，需人工在设置 → MCP 启用并重新载入；插件安装不会自动启动 MCP。
- 可参考 [USER_GUIDE.md](USER_GUIDE.md) 的配置说明；MCP 的权限 / 供应链边界见 [SUPPLY_CHAIN.md](SUPPLY_CHAIN.md)。

### 8.4 Skills 自进化与版本

| 能力 | 说明 | 状态 |
|---|---|---|
| 技能存放 | 用户技能 `~/Documents/HiveHarness/skills/<id>/SKILL.md`；提案 `_proposals/`、用量 `.usage.json`、归档 `_archive/`、历史版本 `_versions/<id>/<timestamp>/`、审计 `_ledger.jsonl`。 | 已完成 |
| 自进化 | 每 10 次工具迭代触发一次反思；优先 patch 现有技能；限制（约 60 字描述、24k 正文）与风险模式扫描；人工批准后才启用。 | 已完成 |
| 使用遥测与归档 | 记录使用计数；长期未使用技能 30 天后归档；提案与历史可追溯。 | 已完成 |
| 版本与回滚 | 覆盖前自动备份历史版本；支持一键回滚；操作写入 `_ledger.jsonl`。 | 已完成 |
| 技能工具 | `list_skills`、`run_skill`；`run_skill` 将技能工作流注入当前回合执行；技能可经插件市场 / 工坊安装。 | 已完成 |

**已知边界**：技能是声明式 `SKILL.md` 工作流，不执行第三方脚本 / handler；自进化需人工批准；风险扫描为启发式，不替代人工审查。

### 8.5 插件市场

- 43 个内置卡片 + GitHub + ModelScope 来源；搜索、粘贴链接导入、批量安装、校验与更新。
- 兼容层：HIVE `plugin.json`、Claude `.claude-plugin/plugin.json`、Claude `marketplace.json`（展开子插件）、MCP `mcp.json` / `.mcp.json` / `server.json`、Claude / VS Code `mcpServers` 对象、GitHub repo / tree / blob / raw 链接、直链 `.hiveplugin.json`、GitLab / Gitee 链接、npm 声明式包（unpkg，只读 package.json / 文件，不执行 install 脚本）、DSH bundle 内声明式 SKILL / MCP、ModelScope skills 链接。
- 安装的 `SKILL.md` 进入 `list_skills` / `run_skill`；随包 MCP 默认停用，需在设置 → MCP 启用并重载；MCP 清单预检。
- GitHub 配额：右上角钥匙按钮可保存 Token（未认证 60 次 / 时，Token 5000 次 / 时）；Token 从 Keychain 惰性装载；API 限流时已导入的 GitHub 仓库改用 `codeload.github.com` zip 安装。
- 未支持 / 有意不执行：DSH market `index.json` 暂不解析；DSH Cordis / TypeScript 代码插件不执行（只读取声明式资产）。HIVE 工坊只生成可审计的声明式插件。
- 安装校验：Git blob / SHA-256 校验、来源清单、子目录 / 多技能包安装。

### 8.6 声明式插件工坊

```text
plugin-studio/<id>/
├── plugin.json          # 清单：名称 / 版本 / 作者 / skills / MCP
├── README.md
└── skills/<id>/SKILL.md # 工作流
```

- 模板：技能包、MCP 连接器、技能 + MCP；编辑 `plugin.json` / `SKILL.md` → 校验 → 安装 → 导出 `.hiveplugin.json`。
- 安装时只写 `SKILL.md` 与 MCP 配置；MCP 默认停用，必须人工审查；`commands` / `hooks` 仅兼容展示，不执行；插件中的脚本不会运行。
- 支持本地导入 `.hiveplugin.json` 分享；插件项目位于 `~/Documents/HiveHarness/plugin-studio/<id>/`。

### 8.7 本地 OpenAI 兼容网关

- 必须设置 Bearer Token；空 Token 不允许启动；使用独立 `gateway_` 线程前缀，不能通过 `thread_id` / `user` 指向主会话。
- 固定 chat 模式 + 只读工具白名单：`read_file`、`list_dir`、`glob`、`grep`、`read_pdf`、`search_memory`、`list_skills`、`run_skill`、`repo_map`、`symbol_search`。
- 不继承写文件、记忆写入、任务面板写入、子代理、MCP 或插件创建工具；流式与非流式使用同一只读配置与拒绝审批兜底；不暴露 `ask_user`。
- 提供 OpenAI 兼容的 `/v1/models` 与 `/v1/chat/completions`（SSE）。

### 8.8 CLI / Headless / IDE 桥（N9）

```bash
swift build
.build/debug/hive version
.build/debug/hive run --workspace . --message "总结仓库状态" --json
.build/debug/hive serve --workspace . --mode chat --port 8787
```

| 能力 | 说明 | 状态 |
|---|---|---|
| `hive run` | 单轮 headless：`--workspace`、`--message` / stdin、`--mode chat` 或 `sandbox`（默认 sandbox）、`--persona` / `--thread`、`--max-rounds` 1–40、`--approval deny` 或 `prompt`（prompt 仅 TTY）、`--json` / `--jsonl`、`--data-dir`、`--keychain-service`。 | 已完成 |
| 模式与审批 | `chat` 只读；`sandbox` 受控工作区（`run_command` 走策略 + Seatbelt）；`--mode full` 明确拒绝；非交互审批一律拒绝；`--approval prompt` 在终端展示 forcePrompt / taint 标记。 | 已完成 |
| JSON / JSONL | `--json` 输出单个最终 outcome（ok、reply、persona、thread_id、run_id、mode、engine、active_model、model_calls、usage、last_usage、trace）；`--jsonl` 输出事件流：chunk、tool、plan、context、fallback、limit、finished、outcome、error。 | 已完成 |
| `hive serve` | 仅监听 `127.0.0.1`；`GET /health`、`POST /v1/run`、`POST /v1/run/stream`（NDJSON，最后 `type=outcome`）；`--port 0` 随机端口；无 CORS / Cookie。 | 已完成 |
| `serve` 鉴权 | chat 默认无 token 只读（配置 token 则需 Bearer）；sandbox 必须 `--token` 或 `HIVE_SERVE_TOKEN`（≥16 字符），无 token 返回 403、错 token 401；非交互审批拒绝；不提供 full。 | 已完成 |
| 复用与隔离 | 复用 AgentLoop / SQLite 运行台账 / 项目规则 / repo map / 自动诊断 / checkpoints / hooks；`--data-dir` 隔离 config / DB / 成本账本等，`--keychain-service` 隔离 Keychain；不打印 token。 | 已完成 |

**已知边界**：`hive serve` 提供自有 JSON / NDJSON 接口，不是 OpenAI `/v1/chat/completions` 兼容（OpenAI 兼容由 App 内 LocalGateway 提供）；无 SSE / WebSocket / 取消端点 / `/v1/runs` 查询；无并发限制器（每请求独立 SQLite 连接）；无细粒度审批回调 / 队列；`--jsonl` 的 `plan` 事件暂无计划 payload、`context` 仅摘要；不提供 MCP / 插件管理；CLI 使用默认内置人格（不读取自定义人格目录）；`--json` / `--jsonl` 的 trace 含工具原始参数与结果，不要把真实密钥放入工具参数。详见 [HEADLESS.md](HEADLESS.md)。

### 8.9 受控浏览器（N8a + N8b，默认关闭）

| 能力 | 说明 | 状态 |
|---|---|---|
| 配置与开关 | 全局 `browserEnabled`（设置 → Agent，默认 false）+ 工作区 `.hive/browser.json` 中 `"enabled": true` 才生效；`allowed_domains` 最多 50（精确域或 `*.example.com` 子域通配，不匹配裸域；不支持 `*` / URL / 端口 / 路径 / IP）；`timeout_seconds` 1–120（默认 30）；`max_text_chars` 500–20000（默认 6000）；缺失即关闭，非法配置 fail-closed。 | 默认关闭 |
| `browser_open` | 启动隔离 headless Chrome + CDP 打开 URL；返回标题、可见文本（截断）、最终 URL、PNG 截图路径与被拦截请求摘要；不返回原始 HTML / 响应头 / cookie；仅完全控制模式；`ToolSelector` 按问题暴露。 | 已完成 |
| `browser_interact` | 同一页面会话最多 12 步声明式动作：`click`（selector）、`type`（selector / text / clear）、`press`（Enter / Tab / Escape / Backspace / 方向键）、`wait`（0–5000 ms）、`scroll`；不执行任意 JS；步骤校验在工具与驱动两层 fail-closed；失败中止并返回错误。 | 已完成 |
| 审批与脱敏 | 每次工具调用强制审批（`forcePrompt=true`，永不复用 10 分钟租约）；审批 detail 标注 `[browser policy]`；`type` 文本在审批 / 结果 / 步骤摘要中替换为 `*** (N chars)`，但运行台账 tool trace 仍记原始参数；读取后标记 taint，后续联网强制新鲜审批。 | 已完成 |
| CDP 拦截与隔离 | `Fetch.enable` 拦截全部导航 / 重定向 / 子资源 / JS fetch：仅 allowlist + 公网 DNS 的 http/https 放行，`about:` / `data:` / `blob:` 内部资源允许；非 http(s)、userinfo、非 allowlist、localhost / 私网 / IP 直连、解析到私网一律 `failRequest`。初始 host 以 `--host-resolver-rules` 固定 IP；独立临时 profile（无用户 cookie / 扩展）；禁止下载；不接用户日常 Chrome；结束清理进程与 profile。 | 已完成 |
| 真实验收 | `HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser` → 9/9：`https://example.com/` 返回 `Example Domain` + PNG（约 1.7 s）；`https://httpbin.org/forms/post` 经 type / click / submit → 最终 URL `/post`（约 4.1 s）。 | 已完成 |

**已知边界**：交互仅单次 `browser_interact` 调用内多步，无跨调用持久会话 / cookie / 登录态；无文件上传、拖拽、contenteditable、iframe 内交互；无视觉理解 / AX 树摘要（仅截图路径 + 可见文本）；输入文本在审批 / 结果中脱敏但 tool trace 仍保存原始参数，不要输入真实密码 / 密钥；Mac CUA 尚未接入；重定向 / 子资源 host 的 DNS rebinding 仅靠「校验时解析 + 请求前拦截」，初始 host 已 pin；Chrome 本身未放入 Seatbelt（依赖 Chrome 自身 sandbox + 隔离 profile + Fetch 拦截），未禁用 JS；下载全部拒绝，无隔离区 / 扫描。详见 [BROWSER.md](BROWSER.md)、[browser.example.json](browser.example.json)。

## 9. 成本、评测与可观测

### 9.1 运行台账与回放

| 能力 | 说明 | 状态 |
|---|---|---|
| 事件台账 | 运行记录持久化到 SQLite `agent.db`；事件覆盖 model、tool、approval、context、plan、question、answer、hook、diagnostic、cost、error 等；支持时间线回放（纯展示，不重复执行副作用）。 | 已完成 |
| 失败恢复 | 失败 / 流式失败时保留用户消息与部分 assistant 输出；启动时把 `running` 记录改为 `interrupted` 并补错误事件；可查看中断 / 失败记录；工具调用 / 结果 / reasoning 写入持久 transcript 并在下一轮可见。 | 已完成 |
| 运行事件落盘 | 运行事件逐条回调写入台账，工具 / 步骤间隙崩溃也能保留已完成事件；后台任务记录尝试次数，重启后标记中断并可手动重试。 | 已完成 |
| 运行日志 UI | 顶栏运行日志：事件时间线、回放、问答回看、「文件」页签、JSON 导出；工具轨迹进入下一轮持久历史。 | 已完成 |
| 历史与上下文 | 原始 checkpoint 取消 40 条硬截断；请求预算由 ContextManager 控制；历史与会话持久化。 | 已完成 |

**已知边界**：进程被强杀（SIGKILL）时的流式部分文本只保留已落盘运行事件，无法保证完整；失败 / 取消回合可恢复；全文归档检索 UI / 按需引用尚未实现；回放不重新执行工具。详见 [ROADMAP.md](../ROADMAP.md) P0-1。

### 9.2 成本 Governor（N10a + COST-2）

| 能力 | 说明 | 状态 |
|---|---|---|
| 开关与配置 | `cost.enabled` 默认 false（关闭时不记账、不限制）；`budget_usd` 默认 0（不设上限但记账）；`period` 为 `daily` / `monthly` / `total`；`cost.prices` 按模型 id 子串覆盖内置示例价格（最长匹配优先，可配 cached 输入价）。 | 默认关闭 |
| 价格口径 | 内置示例价格（可能过期，需按实际账单覆盖，见 [COST_GOVERNOR.md](COST_GOVERNOR.md)）；未知模型按 $0 并标 `priced=false`；Ollama / local-fallback 为 $0；成本按 token 用量估算，不对接账单 API。 | 已完成 |
| 账本与报表 | `~/Library/Application Support/HiveHarness/costs/ledger.jsonl`（CLI 使用 `<data-dir>/costs/`）；每行一条 `CostRecord`；按记录时间过滤 daily / monthly / total；报表含 spent / remaining / tokens / byModel / unpriced / recent；设置 → 成本 面板展示。 | 已完成 |
| 运行前门禁 | 已用尽预算时拒绝新运行，不调用模型（CLI exit 1）。 | 已完成 |
| 运行中暂停 | 达到预算且本轮请求了工具 → 不执行待执行工具，返回 `engine=budget-paused`；已发生模型费用记账；cost 事件记录；下一次新运行仍被预检拦截。 | 已完成 |
| COST-2 自动切换 / 降级 | `cost.on_budget_exceeded = "switch"` + `cost.fallback_model_id`（默认 pause，向后兼容）；预算到达且本轮有工具调用时，若 fallback 可用则记录「成本降级切换」、保留执行本轮工具、下一轮切 fallback 继续；fallback 缺失 / 不可用则回退暂停；实际累计成本（`AgentResult.costUSD` / `costPriced`）入账，账本按主模型记录。 | 已完成 |
| 设置 UI | 设置 → 成本：启用记账 / 预算保护、周期、预算 USD、超限动作（暂停 / 切换降级模型）、fallback 模型 id、周期报表、按模型汇总、最近记录、未定价提示。 | 已完成 |

**已知边界**：价格为估算；失败 / 取消运行的真实 token 未记账；并发运行各自按开始余额判断可能小幅超出；COST-2 仅切换一次，无多级 fallback、无自动切回主模型、无按任务智能路由；fallback 继续时可能超出原预算（实际记账，下一次预检拦截）；ContextManager 仍按初始主模型窗口估算；`byModel` 按主模型归因（总成本正确）；账本无轮转。详见 [COST_GOVERNOR.md](COST_GOVERNOR.md)。

### 9.3 Eval Lab 与 Eval 2.0（N10b）

| 能力 | 说明 | 状态 |
|---|---|---|
| 私有回放评测 Lab | 从真实已完成运行捕获 golden case；离线确定性评分：运行状态、必需 / 禁止工具、工具错误、审批拒绝、token 上限、回复包含 / 排除文本；CLI `./scripts/eval.sh` 的 `capture` / `run` / `list` / `report` 子命令；数据在 `evals/cases.json` / `results.json`；case 可直接编辑 JSON。 | 已完成 |
| 真实重跑 | `./scripts/eval.sh rerun --workspace <专用目录>` 用 AgentLoop / HeadlessRunner 重跑（默认 sandbox，可 `--mode chat`）；`--trials` 1–10；`--models A,B` 生成多个 variant（须在默认 Agent 模型组中）；`--data-dir` / `--keychain-service` 隔离。 | 已完成 |
| 指标与 A/B | pass@k 与 pass^k 逐 case / variant / 整体计算；A/B 输出 headToHead（aWins / bWins / ties）与各 variant 指标；按 pass rate 判定胜负。 | 已完成 |
| LLM judge | case 可配 `judgeRubric` / `judgeMinScore`；`--judge-model` 用独立 chat runner 评分；解析失败 / 异常 fail-closed；judge 费用单独记账，不计入 `trial.costUSD`。 | 已完成 |
| 失败→回归 | `capture-failure <run-id>` 把失败 / 中断 run 的 prompt 变为 `requireCompleted=true` 的回归 case；同一 `sourceRunID` 去重；completed 请用 `capture`。 | 已完成 |
| CI 门禁与报告 | `--gate-pass-rate` / `--gate-pass-power-k`，不达标 exit 1；`--json` 输出 `all_passed` / `gate_failures` / `report`；报告写入 `evals/suite-report.json`；保留 v1 回放与旧 `results.json` 兼容。 | 已完成 |

**已知边界**：真实 rerun / A-B 需用户自备模型 / Key 与预算，smoke 未调用付费模型；A/B 仅在同一默认 Agent 模型组内切换 id，不改 provider / 参数；LLM judge 质量取决于 judge 模型与 rubric；无并发 / 并行 trial、无断点续跑；无 CI workflow 文件（仅 CLI 退出码 / JSON）；无 `cases` 编辑 UI；`--workspace` 必填且提示词可能写文件，建议使用临时 / 专用工作区。详见 [EVAL_V2.md](EVAL_V2.md)。

### 9.4 可观测性与 CI（OBS-1）

| 能力 | 说明 | 状态 |
|---|---|---|
| Trace 导出 | `hive trace export`（按 `--run ID` 或 `--thread ID`）把 RunRecord + 成本账本导出为 OTLP JSON（默认）或 JSONL；`hive trace list` 查看运行；`--out` 写文件；`--json` 输出导出元数据（spans 计数）。 | 已完成 |
| OTLP 结构 | `resourceSpans` / `scopeSpans`；确定性 trace / span ID；root `hive.run` + `gen_ai.chat` / `hive.tool` / `hive.approval` / `hive.diagnostic` / `hive.cost` 等子 span；gen_ai token / model、cost 属性、事件 metadata；completed → OK，其它 → ERROR。 | 已完成 |
| 脱敏与截断 | 字符串属性经 `CapsuleRedactor` 脱敏（Bearer、`sk-`、`ghp_`、`github_pat_`、api_key / secret / password 等）；detail 截断 2000 字符、metadata 500；不导出完整 prompt / 工具参数；纯离线生成，不联网发送。 | 已完成 |
| 成本报表与门禁 | `hive cost report`（`--period` 可选 `daily` / `monthly` / `total`，支持 `--json`）；`hive cost gate --max-spent-usd --max-single-run-usd --max-unpriced`（支持 `--json`）；任一阈值不通过 exit 1；未定价模型按 $0 计，可用 `--max-unpriced` 暴露；空账本默认通过。 | 已完成 |
| JSONL | 第一行为 `type=run` 头，后续每事件一行 `type=event`；行数 = 1 + 事件数；保留全部事件（含 started / finished）。 | 已完成 |

**已知边界**：不自动推送 OTLP / HTTP，无 collector URL / 认证 / 批量发送；无 UI「导出 trace」按钮与 trace 查询 / viewer；粒度为 RunRecord 事件级，无完整 prompt / response / 工具参数全文、无跨 run parent trace；团队多 Agent 需逐个导出；脱敏为启发式，不保证覆盖所有敏感格式；`started` / `finished` 仅体现在根 span；成本门禁依赖已启用账本；无 OTel metrics / logs。详见 [OBSERVABILITY.md](OBSERVABILITY.md)。

## 10. 产物台账与供应链

### 10.1 产物台账与 Handoff Capsule（N11a）

| 能力 | 说明 | 状态 |
|---|---|---|
| 独立产物台账 | `ArtifactLedger` 独立于会话 / 工作区；`artifacts/index.jsonl` + `blobs/<sha256>`；记录 path、kind、size、sha256、run / thread / tool、版本、过期时间；同 path 版本递增；默认保留 30 天；`prune` 清理过期记录与无引用 blob；`restore` 恢复旧版。 | 已完成 |
| 自动记录与 UI | AgentLoop 成功后从工具产出 / 修改文件收集并记录；App 各入口与 Headless / CLI 均记录；设置 → 开发者选项 → 产物台账 可刷新、清理、Finder 中显示、恢复为…。 | 已完成 |
| Handoff Capsule 格式 | DSH Handoff 兼容 Markdown（`# Task handoff capsule` / Task control plane / Recent task conversation / Recent tools invoked / Continuation contract）+ 同名同结构控制面 JSON（`handoffs/state/<sha256(session)24>.json`）。 | 已完成 |
| 导出 | 读取线程消息（最近 3 条 user + 5 条 assistant）、TaskPlan、产物台账、最近工具；`CapsuleRedactor` 对明显凭据脱敏；`--dsh-dir` 可显式复制到 DSH 目录（默认不写）。 | 已完成 |
| 导入 | 解析 DSH / HIVE capsule → 新建 HIVE 线程（首条 user = continuation prompt）+ session 索引 + 控制面；`hive capsule` 提供 `export` / `import` / `preview` / `list`。 | 已完成 |

**已知边界**：产物记录依赖工具返回的 `files` / `changes`，纯 shell 或外部命令写出的文件不在自动台账（可手动 `record`）；目录不记录；>50 MB 文件跳过；blob 保留期默认 30 天不可在 UI 配置；无加密 / 完整性签名（sha256 仅完整性对照）；Capsule 不是无损状态（不含完整工具输出 / 原始日志，消息采样 3+5）；控制面需手动策展或来自 TaskPlan；自动阈值保存 / Handoff 操作条 / compaction 前安全快照未实现；DSH 侧自动发现未接线；导入线程不自动重建 TaskPlan。详见 [ARTIFACTS_HANDOFF.md](ARTIFACTS_HANDOFF.md)。

### 10.2 插件 / 技能供应链安全（N11b）

| 能力 | 说明 | 状态 |
|---|---|---|
| 盖章清单 | `.hive-supplychain.json`（schema `hive.supplychain/v1`）：逐文件 SHA-256 + size、`contentHash`、权限（network / filesystem / mcpServers / hooks / commands / allowedDomains / allowedCommands / executesCode=false / autoExecute=false）、risk、可选 Ed25519 签名。 | 已完成 |
| 签名与信任 | 本地 Ed25519 密钥存于 Keychain `supplychain.signing_key`；`keyID` = sha256(publicKey) 前 16 位；信任库 `supplychain/trusted_keys.json`；`stamp --sign` 默认本地信任该 key；`valid` 仅当 hash 匹配 + 签名有效 + key 受信任。 | 已完成 |
| 审计状态 | 状态区分 valid / unsigned / unstamped / tampered / untrusted；篡改（修改 / 新增 / 缺失文件）标 `tampered` 并指出文件；`audit` 输出计数与逐项风险 / 权限 notes / 问题。 | 已完成 |
| 隔离与恢复 | 将技能 / 插件目录移入 `supplychain/quarantine/items/` 并记录；可恢复（原路径冲突默认拒绝，`--force` 另移后恢复）；技能版本回滚沿用 `_versions`；设置 → 供应链 面板操作。 | 已完成 |
| 声明式边界 | HIVE 不执行插件 TypeScript / handler / hooks / commands；MCP 由 MCPRegistry 单独管理、不自动启动；权限清单是声明式展示，不是执行沙箱策略。 | 已完成 |
| CLI | `hive supplychain` 提供 `audit`、`stamp`、`verify`、`trust`、`quarantine`、`restore`、`list-quarantine`；`audit --strict` 要求无 untrusted / unsigned / unstamped / high-risk，tampered 始终 exit 1；`verify` 仅 valid exit 0。 | 已完成 |

**已知边界**：安装 / 更新未自动盖章，需显式 `stamp`；无 PKI、吊销列表、在线签名验证；信任库为本地 TOFU / 手动信任，`--sign` 默认信任本地 key；权限为声明式推断，未验证实际 MCP 命令；哈希覆盖常规文件（≤500），不覆盖 symlink / 隐藏 `_versions`；无后台监控 / 安装前拦截；隔离仅移动目录，不阻止直接 CLI 读取；大文件未特别限制。详见 [SUPPLY_CHAIN.md](SUPPLY_CHAIN.md)。

## 11. 数据、配置与存储位置

### 11.1 默认位置

| 内容 | 路径 |
|---|---|
| 数据库（对话 / 记忆 / 检查点 / 运行台账） | `~/Library/Application Support/HiveHarness/agent.db` |
| 配置文件 | `~/Library/Application Support/HiveHarness/config.json` |
| 工作区 | `~/Documents/HiveHarness/` |
| 用户人格 | `~/Documents/HiveHarness/personas/<id>.json` |
| MCP 配置 | `~/Documents/HiveHarness/mcp/servers.json` |
| 用户技能 | `~/Documents/HiveHarness/skills/<id>/SKILL.md` |
| 技能提案 / 用量 / 归档 / 历史 / 审计 | `skills/_proposals/<id>.json`、`skills/.usage.json`、`skills/_archive/<id>/`、`skills/_versions/<id>/<timestamp>/`、`skills/_ledger.jsonl` |
| 插件工坊项目 | `~/Documents/HiveHarness/plugin-studio/<id>/` |
| API Key / 网关 Token / 供应链签名密钥 | macOS Keychain（service `com.hiveharness.app`） |
| 成本账本 | `~/Library/Application Support/HiveHarness/costs/ledger.jsonl` |
| 产物台账 | `~/Library/Application Support/HiveHarness/artifacts/index.jsonl`、`artifacts/blobs/<sha256>` |
| 文件检查点 | `~/Library/Application Support/HiveHarness/checkpoints/manifests/<runID>.json`、`checkpoints/blobs/<sha256>` |
| 供应链信任库 / 隔离区 | `~/Library/Application Support/HiveHarness/supplychain/trusted_keys.json`、`supplychain/quarantine/` |
| 自动化状态 / 审计 | `~/Library/Application Support/HiveHarness/automations/state-<workspaceHash>.json`、`automations/audit.jsonl` |
| 团队状态 / 每 Agent 数据 | `~/Library/Application Support/HiveHarness/teams/<team-id>.json`、`team-runs/<task-id>/`；worktree 在工作区 `.hive/worktrees/<team>/agent-N` |
| Handoff 控制面 / 导出 Capsule | `~/Library/Application Support/HiveHarness/handoffs/state/`、`capsules/` |
| Eval 数据 | `~/Library/Application Support/HiveHarness/evals/cases.json`、`results.json`、`suite-report.json` |
| 浏览器截图 | `~/Library/Application Support/HiveHarness/browser/artifacts/<uuid>/screenshot.png` |
| 本地签名证书 / 私钥 | `~/Library/Application Support/HiveHarness/signing/`（权限 600，不进入仓库） |

- App 内所有 AgentLoop 入口默认使用上述位置；`hive run/serve` 等方式可用 `--data-dir` 隔离 config / DB / 账本 / 产物等，`--keychain-service` 隔离 Keychain 服务名（`--data-dir` 本身不隔离 Keychain）。
- QA / 隔离运行：App 支持 `HIVE_DATA_DIR`（覆盖 Application Support/HiveHarness）、`HIVE_WORKSPACE`（覆盖默认工作区）与 `HIVE_KEYCHAIN_SERVICE`（覆盖 Keychain service）；未设置时保持默认行为，适合截图与测试隔离。
- 首次启动会自动迁移旧 `ShizukuClaw` 数据目录与钥匙串项；用量等状态按会话存储在 SQLite `kv_store`。

### 11.2 首次使用与本地签名

1. 打开 App → 设置 → 模型：选择协议，填写 Base URL、模型名与 API Key；或接入本地 Ollama。
2. 选择人格与工作模式，建议先使用「对话」或「安全」模式。
3. 在聊天中提问；需要外部执行 / 写入时按提示审批；`设置 → 帮助` 可查内置文档。

- macOS 的文档目录 TCC 与钥匙串 ACL 绑定 App 的代码签名身份；ad-hoc 签名每次重建都会改变哈希，导致「始终允许」不继承。
- `./scripts/setup_signing.sh` 创建本机自签名身份 `HIVE's Harness Local Signing`，私钥 / 证书保存在 `~/Library/Application Support/HiveHarness/signing/`（权限 600，不入库）；`make_app.sh` 存在该身份时自动签名，否则回退 ad-hoc。
- 首次访问文档目录与钥匙串时各点一次「始终允许」；更换签名身份后需重新授权一次，数据本身不变。该自签名仅用于本机稳定授权，不是 Developer ID 或公证。

### 11.3 密钥与导出注意事项

- 本项目**不包含任何真实 API Key**；Key 由使用者自行在服务商处创建，填入 `设置 → 模型 → 提供商 → API Key`（Keychain）或按需通过环境变量 / 自有 Secret Manager 提供。不要将 Key 写入源码、测试、README、截图或提交到 Git。
- 提交 / 推送前运行 `./scripts/check_secrets.sh` 与 `./scripts/check_secrets.sh --history`；`scripts/install_git_hooks.sh` 可安装 pre-commit 与 pre-push 扫描；CI 对 push / PR 执行完整历史扫描。
- CLI `--json` / `--jsonl`、运行台账、trace、Capsule 导出与 `browser_interact` 的工具轨迹可能包含工具参数原文；不要将真实密码 / 密钥放入工具参数、prompt 或 case。导出脱敏为启发式，不保证覆盖所有格式。

### 11.4 常见错误

- **`LLMError error 0` / 无法解析响应**：通常是 Base URL、模型名、API Key 填反或模型不存在；设置 → 模型 会拒绝把 `sk-...` 填进「模型名」；Key 只放 API Key 字段（Keychain）。
- **HTTP 401 / 404**：检查 Key 与模型 id；DeepSeek 官方可用模型以 `/models` 返回为准。
- **MCP 不出现**：确认 `servers.json` 中对应服务器已启用（`disabled: false` 或 `enabled: true`，或 `servers` 数组内 enabled），并在设置 → MCP 重新载入。
- **审批重复弹窗**：审批租约为 10 分钟，按「工具 + 目标」限定；切换模式、会话或重启 App 后失效。浏览器动作与 taint 后的联网请求被设计为每次强制审批。

### 11.5 与旧版的关系

- Python 原版：[windbreake/ShizukuAgent](https://github.com/windbreake/ShizukuAgent)。
- 旧 Swift 仓库 `windbreake/ShizukuClaw` 仅存档；当前仓库为 [JohnWick6999/HIVEs-Harness](https://github.com/JohnWick6999/HIVEs-Harness)。
- 内部代码名统一为 `HiveHarness`，产品展示名为 **HIVE's Harness**。

## 12. 验证基线

```bash
./scripts/build.sh
./scripts/test.sh
# 408 tests in 83 suites passed
./scripts/check_secrets.sh
./scripts/check_secrets.sh --history
```

- **单元 / 集成测试**：Swift Testing，`408 tests in 83 suites passed`（当前 Beta 基线）。各模块文档末尾的测试计数为对应里程碑的历史快照（例如 M2 验收时为 383 tests / 76 suites）；当前基线以本节与 README 为准。
- **开发运行**：`swift run HiveHarness` 可直接启动调试；常规使用建议 `./scripts/make_app.sh` 生成 `.app`，确保资源 bundle 与签名齐全。
- **Live / 真实验收（默认跳过，按需开启）**：
  - `HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests`：Seatbelt 下临时 Swift 包 `swift test` 通过，网络 denied。
  - `HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests`：默认 `http_get` 固定公网 IP 拉取 `https://example.com` 返回 HTTP 200。
  - `HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser`：真实 Chrome headless 9/9（example.com DOM + PNG；httpbin 表单提交到 `/post`）。
  - `HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests`：真实 Ollama 本地模型经 AgentLoop 返回；需要本机模型。
  - SourceKit-LSP 真实诊断：本机有 `/usr/bin/sourcekit-lsp` 时随测试运行（`Bad.swift` → 1 error）；否则跳过。
- **CLI smoke**：`hive run` JSON / JSONL、stdin、`serve` health / run / stream、鉴权（401 / 403）、`--mode full` 拒绝、Eval capture → rerun → gate、capsule export / preview / import / list、supplychain stamp → verify → tamper → quarantine → restore、team run / review / list / merge 均有验收记录（见 [M2_ACCEPTANCE.md](M2_ACCEPTANCE.md)）。
- **CI**：`.github/workflows/secret-scan.yml` 在 push / PR 上对当前树与完整历史运行密钥扫描；尚无构建 / 测试 CI 矩阵。
- **质量边界**：Chrome、Ollama 等真实依赖测试默认跳过；真实付费模型重跑 / A-B 未在自动化测试中调用；SwiftUI 视图没有自动化 UI 测试；尚无第三方安全审计。

## 13. 已知限制（Beta）

以下为当前 `v0.1.0-beta.1` 的已知边界与未做项，按主题汇总自各模块文档；不应把下列能力理解为已具备。

### 13.1 发布、平台与审计

- Beta 预构建仅面向 Apple Silicon（arm64），不提供 Intel 预构建；其他架构需自行从源码构建，Beta 未验证。
- 未提供自动更新通道（无 Sparkle / appcast）；Beta 构建未做 Developer ID 签名与 Apple 公证；本地自签名仅用于稳定 TCC / Keychain 授权。
- 尚未进行第三方安全审计或渗透测试；安全相关描述仅为当前实现与测试覆盖的说明，不构成安全认证。
- 仅支持 macOS 14+；无 Linux / 容器执行后端；命令沙箱仅 macOS Seatbelt。
- 仓库的 `LICENSE` 为 GPL-3.0；当前 Beta 不承诺长期接口 / 配置兼容性。

### 13.2 Mac CUA 与浏览器

- **Mac Computer Use 未实现**：尚不能控制本机 App（AX、截图、点击 / 输入）；路线图列为 P2 独立项。
- 受控浏览器仅支持 Chrome headless；无跨调用持久会话 / cookie / 登录态，每次调用独立隔离 profile；不接用户日常 Chrome。
- 无文件上传、拖拽、contenteditable、iframe 内交互；无视觉理解 / AX 树摘要（仅截图路径 + 可见文本）。
- 下载全部禁止，无下载隔离区 / 扫描；Chrome 本身不在 Seatbelt 内（依赖 Chrome 自身 sandbox + 隔离 profile + Fetch 拦截）。
- 重定向 / 子资源 host 的 DNS rebinding 仅靠「校验时解析 + 请求前拦截」；初始 host 已 pin IP，其余 host 的 DNS pin 待加强。
- 输入文本在审批 / 结果中脱敏，但运行台账 tool trace 仍记录原始参数；不要把真实密码 / 密钥输入浏览器。

### 13.3 沙箱、网络与凭据

- `run_command` 只支持单一简单命令（无管道 / 重定向 / 串联 / `$()`）；任意 shell 需 full 模式 `shell`（宿主机执行，需审批）。
- 文件元数据探测可能仍可见部分路径存在性；`$TMPDIR`、`~/Library/Caches`、`~/Library/Developer`、`~/.cache` 可写是构建妥协；`xcodebuild` 等可能需更多路径，按实际项目调整。
- 工作区内的 `.hive/policy.json`、`HIVE.md`、`.hive/rules` 等属于工作区输入 / 信任边界；恶意仓库可影响模型行为，但不能绕开系统安全约束、审批与 Seatbelt。
- `http_get` 依赖 `/usr/bin/curl`，不支持需环境代理的网络；重定向到另一个公网 host 允许（重新校验 / 固定）；下载完整响应后再截断；未实现域名 allowlist；taint 是保守的审批强化而非内容级 DLP；不覆盖 full `shell` 的网络。
- 网关 Token 的旧配置迁移失败时会保留旧值并报错，不会静默丢失；Keychain 首次读写可能触发系统授权提示。

### 13.4 自动化、扩展与供应链

- Hooks：同步执行；不支持变量插值；无 `notify` / `prompt` 动作；不注入模型上下文；最多 32 条。
- Automations：仅 App 运行时 15 秒轮询；无后台 daemon / launchd；不补跑错过的 cron；固定只读；cron 日与周同时限制按 AND 匹配；文件监听为轮询 + hash；Git 仅监听 HEAD。
- MCP：仅完全控制模式 + 审批；无细粒度策略 / 每工具白名单；随插件安装的 MCP 默认停用；MCP 服务器不自动启动；由 MCPRegistry 单独管理，不纳入插件 / 技能供应链签名（供应链清单中的 MCP 权限为声明式提示，不验证实际命令）。
- Skills：声明式工作流，不执行脚本；自进化需人工批准；风险扫描为启发式；归档为 30 天阈值。
- 插件市场：DSH market `index.json` 暂不解析；DSH Cordis / TypeScript 代码插件不执行；DSH 声明式 bundle 仅扫描安装 SKILL / MCP；GitHub 搜索受 API 配额限制。
- 供应链：安装 / 更新不自动盖章；无 PKI / 吊销 / 在线签名验证；本地 TOFU 信任；权限为声明式展示而非执行策略；无后台监控 / 安装前拦截；隔离仅移动目录；哈希不覆盖 symlink / 隐藏 `_versions`。
- 插件工坊：`commands` / `hooks` 仅兼容展示不执行；随包 MCP 默认停用。

### 13.5 任务、团队与评测

- 预测任务看板：入口固定在 Header，popover 不可拖拽 / 停靠；无真正拖拽排序（同轮上移 / 下移）；SwiftUI 布局无自动化 UI 测试。
- 团队：要求 Git 仓库；从既有未完成任务创建（不自动新建计划条目）；提示词 / 并发 / 预算创建后不可改；250 ms 轮询；App 重启后不自动恢复运行中团队；合并后不自动跑测试 / CI；不自动清理 worktree / 分支；不自动 push / PR；成本仅为软预算估算、未与 App 成本报表聚合；每 Agent 独立 DB、不共享长期会话；无自动三方合并。
- 子代理：只读隔离，无外部执行；后台任务重启后标记中断、可手动重试，不自动续跑；跨会话任务归属与并发费用上限待后续补齐。
- Eval：真实 rerun / A-B 需用户提供模型、Key 与预算；无并行 trial、断点续跑、CI workflow 文件、cases 编辑 UI；LLM judge 费用不计入 `trial.costUSD`；smoke 不调用付费模型。

### 13.6 成本与可观测

- 成本为按 token 与价格表估算，不对接供应商账单 / 余额；内置示例价格可能过期；失败 / 取消运行的真实 token 未记账；并发运行可能小幅超出；账本无轮转。
- COST-2 仅单次切换 fallback；无多级 fallback、自动切回主模型、按任务智能路由；fallback 继续时可能超出原预算（实际记账，下一次预检拦截）；ContextManager 仍按初始主模型窗口；`byModel` 按主模型归因。
- Trace 仅离线导出；无 OTLP HTTP 推送 / collector / 认证；无 UI 导出按钮 / viewer；无完整 prompt / response / 工具参数全文；无跨 run parent trace；团队多 Agent 需逐个导出；脱敏为启发式。
- 无 OTel metrics / logs；`hive cost gate` 依赖已启用的成本账本；空账本默认通过，保护意义有限。
- 运行日志：SIGKILL 时的流式部分文本无法保证恢复；全文归档检索 UI / 按需引用未实现；回放不重复执行副作用。

### 13.7 知识、诊断与界面细节

- 项目规则全部加载，不按目标文件裁剪；冲突依赖模型理解；无 `@import`。
- 仓库地图为启发式正则，非 AST / LSP；无引用查找 / 调用图 / 语义搜索；无磁盘缓存；大仓库首次索引可能较慢。
- 诊断仅 Swift；无 clangd / 命令型诊断、引用查找、quick fix；每次调用独立 SourceKit-LSP；自动回填只针对工具写入路径；最多 200 条。
- Context Bill 展示最近一次请求而非发送前预览；文件内容级来源与本地 / 云路由标注未实现；分项 token 为估算。
- 文件 Checkpoint 仅文本；二进制 / Office 不覆盖；强杀可能无 snapshot；当前无独立 checkpoint 列表 / 清理 UI；每轮全量扫描文本。
- Git / PR：`review` 为 diff / stat 摘要，不是 LLM 评审；未实现 merge / auto-merge、PR review comments / approve、CI 状态轮询、强推、跨仓库 PR；`gh` 缺失 / 未登录需先处理。
- 产物台账不自动覆盖纯 shell 写出的文件；默认保留 30 天不可在 UI 配；无加密 / 签名；Capsule 非无损；DSH 自动发现未接线；不自动重建 TaskPlan。
- 界面：SwiftUI 视图无自动化 UI 测试；图标、截图与视频以仓库资产为准。

## 14. 规划 / 未做

以下内容来自 [ROADMAP.md](../ROADMAP.md) 与各模块「已知限制 / 后续」，**尚未实现**，不属于 `v0.1.0-beta.1`。时间为探索性，不承诺交付。

### 14.1 近期增强（路线图中已列出，未完成）

- 运行恢复：SIGKILL 时的流式部分文本保存；全文归档检索 UI / 按需引用。
- 运行中审批与网关一致性：后台任务并发 / 费用上限；不可见 `subagent_*` 线程清理；后台任务结果回填会话 / 产物索引、按会话归属；gateway / 后台任务 / MCP 共享同一审批租约语义。
- 任务看板：真正拖拽排序；popover 位置 / 常驻方式可配置；更多视图选项（如筛选、分组折叠）。
- 浏览器：跨调用持久会话 / cookie / 登录态；隔离下载区 + 扫描；Mac CUA；其余 host 的 DNS pin。
- 诊断 / 索引：clangd 与命令型诊断（tsc / pyright / ruff 等）；引用查找 / 调用图；LSP workspace symbol；持久化索引缓存。
- 自动化 / Hooks：后台 daemon / launchd；补跑错过的 cron；FSEvents 文件监听；`notify` / `prompt` 动作；变量插值与输出回注；`post-merge` / `rebase` 触发。
- 团队：App 重启后自动恢复运行中团队；合并后自动跑测试 / CI 门禁；worktree / 分支自动清理；团队级成本账本聚合；自动三方合并 / 冲突解决；团队中跨 Agent 共享会话。
- 成本：多级 fallback / 自动切回主模型 / 按任务路由；失败运行计费；并发硬预算；账本轮转；对接账单 / 余额；OTel metrics / logs；OTLP HTTP 推送 / collector / UI viewer。
- Eval：并行 trial、断点续跑、CI workflow、cases 编辑 UI；A/B 扩展 provider / 参数；对权限违规 / 恢复能力的评分；批量生成回归用例。
- 供应链：安装 / 更新自动盖章；PKI / 吊销 / 在线签名验证；后台监控 / 安装前拦截；更完整的文件覆盖。
- 产物 / Handoff：二进制 / Office 文件快照；checkpoint 列表 / 清理 UI；产物加密 / 签名；自动阈值保存、Handoff 操作条、compaction 前安全快照；DSH 侧自动发现。
- 界面 / 体验：文件拖拽上传与拖拽排序；更多 UI 自动化测试；截图 / 录屏存证；更细的上下文来源（文件级 / 路由）。
- CLI：`hive serve` 的 SSE / WebSocket / 取消端点 / `/v1/runs` 查询、并发限制器、审批队列、MCP / 插件管理、自定义人格目录；OpenAI 兼容端点（现仅 App LocalGateway）。

### 14.2 平台化方向（M3，探索，不承诺时间）

- 可选远程执行器（SSH / Docker / CI）；端到端加密同步；Web / 移动只读控制面；团队策略包。
- Slack / 飞书 / 企业微信 / Notion / Linear / Webhook 等 connector；声明式 connector + automations。
- 本地视觉 / 演示 / 语音多模态闭环；按任务 / 隐私 / 成本路由本地与云模型。
- 可视化 workflow builder（评估后再定）。

### 14.3 明确不做 / 保持差异化

- 不强制云；云端只作为可选执行面，本地优先不变。
- 不默认开放宿主机 shell / 网络；新能力必须带最小权限、审批租约、审计与可回滚。
- 不执行任意 Cordis / TypeScript 插件；维持声明式插件 + 权限清单 / 签名 / 隔离。
- 不把「拖拽画布」作为核心护城河；优先把 Agent 循环做可靠。

## 15. 文档索引

| 文档 | 内容 |
|---|---|
| [README](../README.md) | 项目主页、快速开始、核心能力概览 |
| [USER_GUIDE.md](USER_GUIDE.md) | 用户指南（首个 Beta）：安装、配置、操作与排障 |
| [ROADMAP.md](../ROADMAP.md) | 已完成基线、下一步与明确不做 |
| [M2_ACCEPTANCE.md](M2_ACCEPTANCE.md) | N6–N12、UX-1、OBS-1、COST-2 验收与遗留 |
| [AGENT_GAP_ANALYSIS.md](AGENT_GAP_ANALYSIS.md) | 与主流 Agent 的对照与下一阶段策划 |
| [COMMAND_SANDBOX.md](COMMAND_SANDBOX.md) | N1：策略文件、Seatbelt、审批与边界 |
| [PROJECT_RULES.md](PROJECT_RULES.md) | N2：规则来源、优先级、预算与信任模型 |
| [FILE_CHECKPOINTS.md](FILE_CHECKPOINTS.md) | N3：快照、diff、恢复与冲突保护 |
| [GIT_WORKFLOW.md](GIT_WORKFLOW.md) | N4：审批、参数校验与限制 |
| [SECURITY_N5.md](SECURITY_N5.md) | N5：网关 Token、DNS pinning、taint 守卫 |
| [HOOKS.md](HOOKS.md) | N6a：事件、matcher、审批与审计 |
| [AUTOMATIONS.md](AUTOMATIONS.md) | N6b：cron / 文件 / Git 触发与只读执行 |
| [REPO_INDEX.md](REPO_INDEX.md) | N7a：符号索引、支持语言与预算 |
| [DIAGNOSTICS.md](DIAGNOSTICS.md) | N7b：SourceKit-LSP 与自动诊断回填 |
| [BROWSER.md](BROWSER.md) | N8：allowlist、逐动作审批、CDP 拦截与交互步骤 |
| [HEADLESS.md](HEADLESS.md) | N9：`hive run`、`hive serve`、JSON / JSONL 与安全边界 |
| [COST_GOVERNOR.md](COST_GOVERNOR.md) | N10a + COST-2：价格表、预算门禁与自动降级 |
| [EVAL_V2.md](EVAL_V2.md) | N10b：重跑、pass@k / pass^k、A/B、LLM judge 与 CI 门禁 |
| [ARTIFACTS_HANDOFF.md](ARTIFACTS_HANDOFF.md) | N11a：ArtifactLedger 与 DSH 兼容 Capsule |
| [SUPPLY_CHAIN.md](SUPPLY_CHAIN.md) | N11b：哈希 / 权限清单、Ed25519、隔离与恢复 |
| [TEAM_WORKTREES.md](TEAM_WORKTREES.md) | N12：并行 Agent、合并审查与团队面板 |
| [TASK_PANEL_UX.md](TASK_PANEL_UX.md) | UX-1：Header 任务入口 / popover 看板与显示策略 |
| [OBSERVABILITY.md](OBSERVABILITY.md) | OBS-1：OTLP / JSONL trace 与成本 CI 门禁 |
| [DESIGN_ICON.md](DESIGN_ICON.md) | 应用图标、品牌标识与生成方式（蜂巢之门 / The Hive Gate） |
| 示例配置 | [policy.example.json](policy.example.json) · [hooks.example.json](hooks.example.json) · [automations.example.json](automations.example.json) · [browser.example.json](browser.example.json) |

## License

本项目以 **GPL-3.0** 发布，完整条款见 [LICENSE](../LICENSE)。HIVE's Harness 是 Python 版 [ShizukuAgent](https://github.com/windbreake/ShizukuAgent) 的 Swift 原生重写，内部代码名 `HiveHarness`。
