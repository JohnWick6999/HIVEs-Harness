# HIVE's Harness

> 本地优先的 macOS 智能体。Swift 原生、零第三方依赖,模型、记忆、技能与密钥都留在你的机器上。

**HIVE's Harness** 是一个可独立运行的 Apple 原生 Agent:多模型对话、工具调用、任务计划、上下文压缩、长期记忆、Skills 自进化、插件市场、MCP、本地 OpenAI 兼容网关与可审计运行日志。

项目前身为 Python 版 [ShizukuAgent](https://github.com/windbreake/ShizukuAgent),本仓库是 Swift 原生重写;内部代码名统一为 `HiveHarness`,产品展示名为 **HIVE's Harness**。

> 后续研发、安全审计与评测路线见 [ROADMAP.md](ROADMAP.md);主流 Agent 能力差距与下一阶段开发策划见 [docs/AGENT_GAP_ANALYSIS.md](docs/AGENT_GAP_ANALYSIS.md)。

## ✨ 功能特性

| 能力 | 说明 | 状态 |
|---|---|---|
| 💬 流式聊天 | 可折叠侧边栏(品牌/工作区/会话/用户)、多会话、分支、撤销、SSE、工具轨迹 | ✅ |
| 🙋 主动澄清 | 多问题向导(可回退/保留选择/动画切换);推荐项/自由补充;三档偏好 | ✅ |
| 🧠 多模型 | 多提供商、模型组回退、Keychain API Key、模型管理 UI | ✅ |
| 🧩 API 协议 | Chat Completions(默认)/ Responses / Anthropic Messages 三种格式 | ✅ |
| 🎭 通用人格 | 7 个通用内置人格;可覆盖、恢复默认;自定义人格可增删 | ✅ |
| 🛠️ 工具与审批 | 底部权限切换、按问题选工具、多工具并行、默认 12 轮 | ✅ |
| 🛡️ 工作区命令沙箱 | sandbox 模式可在 Seatbelt 内运行白名单测试/构建命令;网络默认关闭、敏感读取/越界写/危险命令拦截、审批与运行台账 | ✅ |
| 📜 项目规则 | 自动加载 `HIVE.md`/`AGENTS.md`/`CLAUDE.md`/`.hive/rules`;目录越深越优先;Context Bill 来源/条数;设置页查看/开关 | ✅ |
| 🧷 文件检查点 | 每轮自动快照文本文件;运行日志「文件」页签看 diff;恢复单文件/整轮;hash 冲突保护、force、保留/GC | ✅ |
| 🌿 Git/PR 工作流 | 分支/暂存/提交/worktree/推送/PR;变更与远端操作强制审批;从不 force/自动 push | ✅ |
| 🔐 安全收尾（N5） | 网关 Token 入 Keychain;`http_get` 固定 DNS IP + 逐跳重校验;读取不可信网页后再联网强制重审 | ✅ |
| ⚡ 本地 Hooks（N6a） | `.hive/hooks.json` + 全局显式开关;run/tool/file/git 事件触发受控命令;审批与运行台账 | ✅ |
| ⏰ 本地 Automations（N6b） | cron 定时/文件监听/Git HEAD 触发只读 Agent;默认关闭、状态/审计持久化、设置页立即运行 | ✅ |
| 🗺️ 仓库地图（N7a） | 增量符号索引、repo map 注入上下文/Context Bill、repo_map/symbol_search 只读工具 | ✅ |
| 🩺 诊断 / LSP（N7b） | SourceKit-LSP 真实诊断、`diagnostics` 工具、写后自动诊断回填 AgentLoop、diagnostic 台账事件 | ✅ |
| 🌐 受控浏览器（N8a） | Chrome headless + CDP;双开关+域名 allowlist;逐动作强制审批;Fetch 拦截全部请求;隔离 profile/禁下载;DOM 摘要+截图 | ✅ |
| 🖱️ 浏览器交互（N8b） | `browser_interact` click/type/press/wait/scroll 多步;步骤校验;输入文本审批脱敏;真实 httpbin 表单提交 | ✅ |
| 🖥️ CLI / Headless / IDE 桥（N9） | `hive run --json/--jsonl`;`hive serve` loopback HTTP(health/run/stream);chat 只读 / sandbox 受控 + token;复用 AgentLoop/台账 | ✅ |
| 💰 成本 Governor（N10a + COST-2） | 价格表+JSONL 账本+周期报表;运行前门禁;运行中达预算暂停/可选自动切换降级模型;设置→成本面板 | ✅ |
| 🧪 Eval 2.0（N10b） | `rerun` 真实重跑、pass@k/pass^k、A/B 对比、LLM judge、失败→回归、CI 门禁 | ✅ |
| 📦 产物台账 / Handoff（N11a） | 独立产物索引(版本/hash/blob/保留期/恢复);DSH 兼容 Capsule 导出/导入;`hive capsule` CLI | ✅ |
| 🛡️ 供应链安全（N11b） | `.hive-supplychain.json` 权限/哈希清单;Ed25519 签名+信任库;篡改检测/审计;隔离/恢复;`hive supplychain` CLI | ✅ |
| 🧑‍💻 worktree 团队（N12a） | 每任务独立 worktree/分支;并发 2–4;暂停/恢复/取消;软预算;自动提交;合并审查/冲突策略;`hive team` CLI | ✅ |
| 👥 团队面板（N12b） | 设置→团队:用预测任务面板创建团队;任务状态回写 TaskPlan;暂停/恢复/取消;审查/合并;进度实时刷新 | ✅ |
| 🪟 自适应任务面板（UX-1） | 无任务隐藏;有任务右上角小胶囊;点击展开紧凑卡片(336pt/滚动);header 快速添加任务 | ✅ |
| 📈 可观测性 / CI（OBS-1） | `hive trace export` OTLP JSON/JSONL(gen_ai/tool/cost/approval、脱敏);`hive cost report|gate` 成本 CI 门禁 | ✅ |
| 📎 对话附件 | 上传文件到工作区、附件卡片、Agent 可读取 | ✅ |
| 🧠 模型/推理 | 底部切换当前 API 模型、弹出面板 5 档推理粗滑块、能量轨道/彗尾 | ✅ |
| 🪟 沉浸式界面 | 隐藏标题栏、HIVE'S 品牌、全区域可调 Liquid Glass、主题切换 | ✅ |
| 📋 Markdown | 标题/列表/引用/代码/分隔线/管道表格 | ✅ |
| 🪟 内置预览 | WKWebView 网页 + QuickLook 文档/图片 + 右侧产物栏 | ✅ |
| 🧭 对话轮次轨 | 右侧轮次条,悬停摘要,点击跳转,滚动历史 | ✅ |
| 📐 可调侧栏 | 拖动右边缘调宽,200–360pt,自动保存 | ✅ |
| 🗂️ 会话管理 | 重命名、删除、归档/恢复;归档保留聊天记录 | ✅ |
| 📏 上下文自适应 | 按模型名自动匹配窗口(DeepSeek Flash 100M)、圆环/预算同步;Context Bill 来源账单 | ✅ |
| 🧑‍🤝‍🧑 子代理 | 单子代理、2–4 并行代理集群、只读隔离上下文 | ✅ |
| 🕒 后台任务 | 子代理后台运行、状态/结果面板、取消、重启恢复与手动重试 | ✅ |
| 🧾 代码变更 | 写文件后底部浮窗;悬停查看行级 diff | ✅ |
| 📊 Microsoft Office | Word/Excel/PowerPoint 读取、创建、导出 PDF | ✅ |
| 📋 预测任务面板 | 下一轮/后续任务预测、用户执行中实时增删改、Agent 自动更新与 revision 合并 | ✅ |
| 🧾 运行日志 | 模型/工具/审批/压缩时间线,事件回放、问答回看与 JSON 导出;失败轮次恢复与中断检测;工具轨迹进入下一轮持久历史 | ✅ |
| 📊 AI 用量 | 底部状态条:token、缓存命中、模型轮数、运行/工具次数;按会话持久化 | ✅ |
| ❓ 内置帮助 | 设置 → 帮助;左侧分组索引 + 搜索,内嵌完整设置/操作/故障文档 | ✅ |
| 🧩 MCP | stdio + Streamable HTTP;`servers.json` 管理 | ✅ |
| 🧬 Skills 自进化 | 轨迹反思、patch 优先、风险扫描、使用遥测、30 天归档 | ✅ |
| 🔁 技能版本 | 覆盖前自动备份、历史版本、一键回滚、`_ledger.jsonl` | ✅ |
| 🏪 插件市场 | 43 个内置卡片 + GitHub + 魔搭;展开/批量安装/校验/更新 | ✅ |
| 🧠 长期记忆 | 待复核收件箱、采纳/忽略、规范化去重、来源/置信度/检索次数可审计 | ✅ |
| 🌐 本地网关 | Bearer Token 强制、只读工具白名单、独立会话;OpenAI 兼容 `/v1/models`、`/v1/chat/completions`(SSE) | ✅ |
| 💻 工作台 | 文件浏览、Git status/diff、Shell(完全控制 + 确认) | ✅ |
| 🖥️ 本地模型 | Ollama 自动发现、一键接入/设为首选、视觉/上下文识别、本地与云模型同面板切换 | ✅ |
| 🔒 本地优先 | 数据在本地 SQLite / Documents;API Key 在钥匙串 | ✅ |

## 🎨 界面与交互

- **蜂巢视觉**:暖琥珀六边形标识、柔和径向光、玻璃卡片、低对比 hairline。
- **聊天**:助手消息带头像与块级 Markdown(标题/段落/列表/引用/代码/分隔线);代码块带语言标签与一键复制;用户气泡右对齐。
- **代码变更**:写文件后底部出现 `N 个文件 +X −Y` 浮窗,悬停打开行级 diff。
- **子代理**:侧边栏「后台任务」查看后台子代理;主 Agent 可用 `run_subagent` / `run_subagent_cluster`。
- **空状态**:四张任务引导卡,点击填入输入框而不是直接发送。
- **输入**:大圆角浮层,聚焦时琥珀描边;发送按钮渐变。
- **侧边栏**:参考 DSH 的左侧工作区结构,顶部品牌、工作区/会话/功能分组,底部本地用户点击进入设置;可折叠为 64pt 图标栏。
- **设置**:8 个 Tab 改为侧边栏设置中心,避免拥挤;保留同一主题。
- **提问卡**:不弹模态框,内联在输入区上方;选项可多选、标推荐、自由补充、一键跳过。

## 🏗️ 架构

```text
┌──────────────────────────────────────────────┐
│              HiveHarness (SwiftUI)           │
│  聊天 / 设置 / 插件市场 / 工作台 / 运行日志    │
└──────────────────────┬───────────────────────┘
                       │
┌──────────────────────▼───────────────────────┐
│            HiveHarnessCore (SPM)             │
│  AgentLoop · LLM · Storage · Tools · Persona │
│  MCP · Skills · Marketplace · Gateway        │
│  Workbench · Config · Plugin                 │
└──────────────────────────────────────────────┘
```

- 单一共享核心 `HiveHarnessCore`,纯 Foundation + Swift Concurrency,可复用到 iOS / watchOS / visionOS。
- macOS App `HiveHarness` 只负责 UI 与系统集成。
- 零第三方依赖:系统 SQLite3、Security、LocalAuthentication、Network、CryptoKit。

## 🚀 构建与运行

```bash
# 单元测试(自动选择 Xcode 工具链)
./scripts/test.sh

# 开发运行(直接弹窗)
swift run HiveHarness

# 打包为 .app 并启动
./scripts/make_app.sh
open build/HiveHarness.app
```

要求:macOS 14+,Xcode 27.1(或可编译 Swift 6.2 的工具链)。

## 🎭 人格系统

内置 7 个通用人格,不含二次元角色:

| id | 人格 | 用途 |
|---|---|---|
| `assistant` | HIVE | 通用助手(默认) |
| `engineer` | 工程师 | 实现、调试、审查与验证 |
| `researcher` | 研究员 | 技术调研与证据分析 |
| `writer` | 写作助手 | 结构、语气与编辑 |
| `analyst` | 数据分析师 | 数据口径、指标与结论 |
| `planner` | 项目规划师 | 目标拆解、里程碑与风险 |
| `tutor` | 学习导师 | 分步讲解与理解检查 |

规则:

- **内置人格不可删除**;编辑后保存为你的覆盖版本,可随时「恢复默认」。
- **自定义人格**可新建、编辑、删除。
- 内置模板在 App 资源中;用户覆盖与自定义人格在:
  `~/Documents/HiveHarness/personas/<id>.json`
- 系统提示词由模板 + 行为规则 + 回复风格 + 行为规划组成。

## 🙋 主动澄清(ask_user)

当关键信息缺失且不同选择会显著改变方案时,Agent 会调用 `ask_user` **真正暂停工具循环**,等待界面回答后再继续。

自研点(针对主流 Agent 的常见不足):

- **不是装饰性提问**:答案会作为工具结果回填给模型,影响后续计划。
- **多问题向导**:一次 `ask_user` 可提交 2-4 个问题;用户可上一步/下一步,选择与自由补充逐题保留,最后统一提交。
- **流畅切换**:问题卡使用弹簧动画与推入/推出过渡,底部进度点指示当前位置。
- **先推断再问**:系统提示要求先从上下文/记忆/工具结果推断;能确定就不问。
- **可配置偏好**:设置 → Agent 可选「关闭 / 平衡(2 问)/ 积极(4 问)」。
- **问题预算**:每轮提问数由偏好决定,重复问题会被 gate 拦截,避免“问题轰炸”。
- **推荐项 + 自由补充**:选项可标 `recommended`,但用户始终可写自己的答案。
- **可跳过**:跳过时要求模型采用最保守、可逆的默认方案,并说明假设。
- **可审计**:问题与回答写入运行日志 `question` / `answer` 事件;运行日志新增「问答」页签,直接回看问与答。
- **通道隔离**:网关请求没有 UI 通道,不暴露 `ask_user`,避免外部调用永久挂起。

## 📊 AI 用量

聊天底部有一条常驻状态条:

- **tokens**:Prompt / Completion / 总计
- **缓存命中**:命中 token 数与命中率(来自模型返回的 usage)
- **调用**:模型轮数、用户运行次数、工具调用次数、平均每次 token
- 点 ⓘ 查看明细;菜单可「复制统计」「清零当前会话」

缓存字段兼容:

- OpenAI `usage.prompt_tokens_details.cached_tokens`
- DeepSeek `usage.prompt_cache_hit_tokens`
- 流式请求会带 `stream_options.include_usage`,以便最后一个 chunk 返回 usage

统计按会话保存在 SQLite `kv_store` 的 `usage.<thread_id>`,切换会话自动加载;模型未返回 usage 时用本地估算兜底。

上下文圆环同样优先使用模型返回的真实 prompt token(上次请求);只有提供商未返回 usage 时才显示本地估算。明细里会同时列出两者,避免“估算当实际”。

## 🧯 常见错误

- **`LLMError error 0` / 无法解析响应**:通常是 Base URL、模型名、API Key 填反或模型不存在。设置 → 模型会拒绝把 `sk-...` 填进“模型名”;Key 只放 API Key 字段(Keychain)。
- **HTTP 401/404**:检查 Key 与模型 id;DeepSeek 官方可用模型以 `/models` 返回为准。
- **MCP 不出现**:`servers.json` 中 `enabled` 必须为 true,并在设置 → MCP 重新载入。
- **审批重复弹窗**:改为 10 分钟审批租约,按「工具 + 目标」限定(如 `shell:git status`、`http_get:GET:example.com`、路径或本地 Agent);切换工作模式、会话或重启 App 后失效。

## 🌐 联网与天气

Agent 内置 `http_get`(受审批保护的 HTTP GET):

- 可查询天气、公共 API、网页与文档
- 示例:`https://wttr.in/Yingkou?format=%l:+%c+%t+%w+%h`
- 仅完全控制模式可用,执行前会请求审批
- 只允许公开 `http/https`;本机/私网地址、DNS 解析到私网、十进制/十六进制/IPv6 绕过与重定向到私网均会被拒绝
- 禁止 `Authorization`、`Cookie`、`Host` 等敏感请求头默认外发
- 响应最多 16k 字符,避免撑爆上下文

所以“查询营口天气”会走真实联网请求,而不是先尝试本机 CLI 或声称无法联网。



## 🌐 本地网关安全

- 必须设置 Bearer Token;空 Token 不再允许启动网关
- 网关使用独立 `gateway_` 线程前缀,不能通过 `thread_id/user` 指向主会话
- 网关固定 chat 模式 + 只读工具白名单:`read_file`、`list_dir`、`glob`、`grep`、`read_pdf`、`search_memory`、`list_skills`、`run_skill`
- 不继承写文件、记忆写入、任务面板写入、子代理、MCP 或插件创建工具
- 流式与非流式使用同一只读配置与拒绝审批兜底

## 🧠 记忆 v2：待复核收件箱

- 自动捕获的长期记忆先进入「待复核」,不会立刻参与检索/注入模型上下文
- 设置 → 记忆 顶部显示待复核条目:可选择「采纳」或「忽略」
- 检索为 FTS5 trigram 词法命中 + 字符向量余弦 + 置信度微加权的混合排序;FTS 索引随增删改自动同步
- 采纳后变为 active,并提升置信度;忽略会删除该条
- 同 persona/kind 的规范化正文自动去重;手动添加相同内容可将 pending 提升为 active
- `search_memory` / 上下文注入只读取 active 记忆
- 手动添加与 `add_memory` 工具写入默认 active
- 检索排序:词法命中 + 字符向量 + 置信度 + 时间衰减(30 天半衰期,最近使用优先) + 使用次数微加权
- 记忆可「归档」:不删除、不参与检索/上下文;在「已归档」中可恢复或彻底删除
- 检索 API 支持 `offset` 分页
- 删除会话时:未复核的自动记忆随之清理;已启用/手动/归档记忆保留并解除来源会话;启动时 30 天未复核自动记忆自动归档
- 设置 → 记忆 顶部搜索框可实时过滤待复核/已启用/已归档记忆

## 🧾 Context Bill

上下文圆环弹层展示最近一次模型请求的可审计账单:

- 系统提示
- 长期记忆（条数与前几条内容）
- 技能索引
- 预测任务面板
- 压缩摘要
- 对话历史
- 工具结果（工具名/条数）
- 工具定义
- 消息/工具固定开销

分项 token 为本地估算,分项之和与 `estimatedTokens` 对齐;账单随 `SessionContextState` 持久化,bill 缺失的旧记录自动兼容。当前展示的是**最近一次请求**的账单。

## 🧪 私有回放评测 Lab + Eval 2.0

`EvalLab` 把真实运行记录变成私有回归用例,离线评测不调用付费 API;N10b 增加真实重跑/pass^k/A-B/LLM judge/失败→回归/CI 门禁:

```bash
# 1) 从一个已完成运行捕获 golden case
./scripts/eval.sh capture <run-id> [case-name]

# 2) 对最近匹配运行做确定性评测
./scripts/eval.sh run

# 查看/报告
./scripts/eval.sh list
./scripts/eval.sh report
```

- 数据位置:`~/Library/Application Support/HiveHarness/evals/cases.json` 与 `results.json`
- 评测项:运行状态、必需/禁止工具、工具错误、审批拒绝、token 上限、回复包含/排除文本
- case 可直接编辑 JSON;`evaluate` 按同 persona + 同 prompt 选择最新运行
- **Eval 2.0**:`./scripts/eval.sh rerun --workspace <专用目录> [--trials k] [--models A,B] [--judge-model default] [--gate-pass-rate 0.8]` → `evals/suite-report.json`;`capture-failure <run-id>` 失败→回归
- `--models A,B` A/B 对比;pass@k 与 pass^k 同时输出;LLM judge 由 case 的 `judgeRubric`/`judgeMinScore` 控制(fail-closed)
- CI:`--gate-pass-rate` / `--gate-pass-power-k` + 退出码 + `--json`
- 完整说明:[docs/EVAL_V2.md](docs/EVAL_V2.md)
- 后续会接真实模型重跑、候选模型/人格/技能 A/B、pass^k 与 CI 门禁

## 🔐 API Key 与安全

本项目**不包含任何真实 API Key**。所有模型 Key 都必须由使用者自行创建并填入本机：

```text
设置 → 模型 → 提供商 → API Key
Key 只保存在 macOS Keychain，不写入 config.json。
```

也可以使用环境变量或你自己的 Secret Manager。请勿把 Key 写入源码、测试、README、截图或提交到 Git。

提交前请运行：

```bash
./scripts/check_secrets.sh
./scripts/check_secrets.sh --history
```

`scripts/install_git_hooks.sh` 可安装 pre-commit 与 pre-push 扫描；CI 也会执行完整历史扫描。

## 🧩 API 协议格式

Provider 现在支持三种 API 协议,在「设置 → 模型 → 提供商 → API 协议」选择:

| 格式 | 端点 | 适用 |
|---|---|---|
| `Chat Completions` | `/chat/completions` | 默认，OpenAI 兼容 / DeepSeek 官方 / 绝大多数中转 |
| `Responses` | `/responses` | OpenAI Responses / Codex 风格;DeepSeek 原生支持 |
| `Anthropic Messages` | `/v1/messages` | Anthropic / Claude Code 生态;DeepSeek 的 base URL 为 `https://api.deepseek.com/anthropic` |

说明:

- **默认仍是 Chat Completions**,旧配置没有新字段时自动回落到该格式,现有 Provider 行为不变
- Responses 是**无状态**接口,每次自动回传完整 input;流式结束事件为 `response.completed`,没有 `data: [DONE]`
- Responses 的 reasoning / function_call / cached token 会映射到统一的 reasoning、toolCalls、usage
- Anthropic 使用 `x-api-key`、顶层 `system`、`tool_use` / `tool_result` 内容块
- DeepSeek 填 `https://api.deepseek.com` 时会自动补 `/anthropic`;自定义代理请填写完整 base URL
- Ollama 只支持 Chat Completions,格式选择会自动忽略

## 💰 成本 Governor（N10a）

- 设置 → **成本**：启用记账/预算保护、周期(daily/monthly/total)、预算 USD、**超限动作(暂停/切换降级模型)+ fallback 模型 id**、报表(周期花费/预算进度/按模型/最近记录)
- **COST-2 自动切换/降级**：`cost.on_budget_exceeded = "switch"` + `cost.fallback_model_id`;预算到达且本轮有工具调用时,若 fallback 可用则记录「成本降级切换」、保留执行本轮工具、下一轮切换到 fallback 继续;找不到 fallback 回退暂停;fallback 上不再反复暂停;实际累计成本/定价写入账本(`AgentResult.costUSD/costPriced`),下一次新运行仍被预检阻止;详见 [COST_GOVERNOR.md](docs/COST_GOVERNOR.md)
- 价格表：内置示例估算 + `config.json` `cost.prices` 按模型子串覆盖；未知模型 $0 标记未定价；ollama/local-fallback $0
- 账本：`~/Library/Application Support/HiveHarness/costs/ledger.jsonl`(JSONL)；CLI `--data-dir` 用其下 `costs/`
- 预算门禁在 AgentLoop 内：运行前已用尽 → 拒绝且不调用模型；运行中达到预算 → 暂停后续模型调用、**不执行本轮待执行工具**，返回 `budget-paused`；不自动切换模型
- 运行事件新增 `cost`(成本预算/模型成本/成本预算暂停)；成功后写 CostRecord(`run_id/model/tokens/cost_usd/priced`)
- 默认关闭预算保护；关闭时不记账、不限制
- 详细定价/周期/限制：[docs/COST_GOVERNOR.md](docs/COST_GOVERNOR.md)
## 📈 可观测性与 CI（OBS-1）

- `hive trace export (--run ID | --thread ID)`：把 RunRecord+成本账本导出为 **OTLP JSON**（resourceSpans/scopeSpans，确定性 trace/span ID，root `hive.run` + `gen_ai.chat`/`hive.tool`/`hive.approval`/`hive.diagnostic`/`hive.cost` 子 span，gen_ai token/model、cost 属性）或 **JSONL**
- 字符串属性脱敏（`CapsuleRedactor`）、detail 截断；不联网发送、不导出完整 prompt/工具参数
- `hive trace list` 查看运行；`--out` 写文件；`--json` 输出导出元数据（`spans` 正确计数）
- `hive cost report` / `hive cost gate --max-spent-usd --max-single-run-usd --max-unpriced`：周期成本报表与 CI 门禁；失败 exit 1；`--json` 可接 CI
- 文档:[OBSERVABILITY.md](docs/OBSERVABILITY.md) · 限制:无 OTLP 推送/collector/UI viewer；成本门禁依赖已启用账本
- 后续:自动模型切换/降级、OTel metrics/logs

## 🧑‍💻 worktree 并行 Agent 团队（N12a）

- `TeamCoordinator`:每任务一个独立 git worktree + 分支(`hive/<team>/agent-N` → `.hive/worktrees/...`),sandbox Agent(HeadlessRunner/AgentLoop)执行
- 并发上限 2...4;`pause` 只停新任务(运行中完成)、`resume` 继续、`cancel` 取消排队(核心测试覆盖)
- 团队软预算:启动前检查已花费,达到后剩余 queued → `skippedBudget`(不中断运行中)
- 自动提交 worktree 改动;不自动合并/推送;每 agent 独立 DB(`team-runs/<task-id>`)避免并发 SQLite 冲突
- `TeamMergeService`:合并前只读 review(diff/commits/merge-tree 冲突预检);merge 默认冲突 abort 恢复工作区;可选 `prefer-branch`/`prefer-base` 显式覆盖
- 状态持久化 `teams/<team-id>.json`;CLI:`hive team run|list|review|merge`
- **App 团队面板(N12b)**:设置 → 团队;用当前预测任务面板未完成项创建团队(最多 4 个);任务状态回写 TaskPlan(排队/运行/完成/失败/取消,保留用户条目);暂停/恢复/取消;审查/合并菜单;每 250ms 刷新进度
- 文档:[TEAM_WORKTREES.md](docs/TEAM_WORKTREES.md) · M2 验收:[M2_ACCEPTANCE.md](docs/M2_ACCEPTANCE.md)

## 🛡️ 供应链安全（N11b）

- `.hive-supplychain.json`:每文件 SHA-256 + contentHash、权限清单(network/filesystem/MCP/hooks/commands/executesCode=false/autoExecute=false)、risk、可选 Ed25519 签名
- 设置 → **供应链**:计数摘要(valid/unsigned/unstamped/tampered/untrusted/high-risk)、逐项权限 notes/问题、隔离/恢复、隔离区列表
- 签名:本地 Keychain key `supplychain.signing_key`;信任库 `supplychain/trusted_keys.json`;`valid` 仅当 hash 匹配 + 签名有效 + key 受信任
- 篡改(修改/新增/缺失文件)标 `tampered` 并指出文件;未签名/未盖章/未信任分开展示
- 隔离:目录移入 `supplychain/quarantine/items/` + 记录;可恢复(冲突需 `--force`);技能版本回滚沿用 `_versions`
- 保持声明式:HIVE 不执行插件 TypeScript/handler/hooks/commands;MCP 由 MCPRegistry 单独管理/不自动启动
- CLI:`hive supplychain audit|stamp|verify|trust|quarantine|restore|list-quarantine`
- 文档:[SUPPLY_CHAIN.md](docs/SUPPLY_CHAIN.md) · 限制:安装未自动盖章、无 PKI/吊销、本地 TOFU 信任

## 📦 产物台账 / Handoff Capsule（N11a）

- **产物台账**:`ArtifactLedger` 独立于会话/工作区;`artifacts/index.jsonl` + `blobs/<sha256>`;记录 path/kind/size/sha256/run/thread/tool/version/expiresAt;同 path 版本递增;默认保留 30 天;`prune` 清过期+无引用 blob;`restore(recordID:to:)` 恢复旧版
- AgentLoop 成功后自动从工具产出/修改文件记入台账;App 全部 AgentLoop 入口与 Headless/CLI 都记录;设置 → **产物台账** 可刷新/清理/Finder/恢复为…
- **Handoff Capsule**:DSH Handoff 兼容 Markdown(`# Task handoff capsule` / Task control plane / Recent conversation / Recent tools / Continuation contract)+同名同结构控制面 JSON(`handoffs/state/<sha256(session)24>.json`)
- 导出读取线程消息(3 user+5 assistant)/TaskPlan/产物台账/最近工具;明显凭据脱敏;`--dsh-dir` 可显式复制到 DSH 目录
- 导入 DSH/HIVE capsule → 新 HIVE 线程(首条 user = continuation prompt) + session 索引 + 控制面;`hive capsule export|import|preview|list`
- 文档:[ARTIFACTS_HANDOFF.md](docs/ARTIFACTS_HANDOFF.md)
- ⏳ N11b 插件/技能权限清单、哈希/签名、隔离/回滚待续

## 🖥️ CLI / Headless / IDE 桥（N9）

- `swift build` → `.build/debug/hive`
- `hive run --workspace . --message "…" [--mode chat|sandbox] [--json|--jsonl]`：单轮 headless；默认 sandbox 受控工作区；`--mode chat` 只读；`--mode full` 明确拒绝（无 UI 审批）
- `hive serve`：仅 127.0.0.1；`GET /health`、`POST /v1/run`、`POST /v1/run/stream`（NDJSON：chunk/tool/plan/context/fallback/limit/finished/outcome/error）
- `serve` 默认 chat 只读（可无 token）；`--mode sandbox` 必须 `--token`/`HIVE_SERVE_TOKEN`（≥16 字符，Bearer 鉴权）；非交互审批一律拒绝
- 复用 AgentLoop / SQLite 运行台账(`run_id`)/项目规则/repo map/诊断/checkpoints/hooks；`--json` 最终 outcome，`--jsonl` 实时事件流
- 文档：[HEADLESS.md](docs/HEADLESS.md)；测试 5 个 + CLI 手工 smoke（本地回退，无真实模型调用）

## 🌐 受控浏览器（N8a）

- 设置 → Agent →「启用受控浏览器」(`browserEnabled` 默认 false) + `.hive/browser.json` `enabled=true` + `allowed_domains`
- 仅完全控制模式;`browser_open` 每次动作强制审批(不复用租约);浏览器内容标记 taint,后续联网需新鲜审批
- Chrome headless + CDP:导航预检(allowlist+公网)、`Fetch.enable` 拦截**所有**导航/重定向/子请求(非 allowlist/localhost/私网/IP 直连一律 failRequest)、初始 host IP pin、独立临时 profile、禁止下载
- 返回标题/可见文本/最终 URL/PNG 截图路径/被拦截请求;不返回原始 HTML/cookie;截图在应用支持目录 `browser/artifacts/<uuid>/`
- `browser_interact`:同一页面内最多 12 步 click/type/press/wait/scroll;仅声明式动作,不执行任意 JS;步骤摘要/审批 detail 隐藏输入文本(但 tool trace 仍记原始参数,勿输入真实密钥)
- 真实 Chrome 验收:`HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser` → example.com `Example Domain` + PNG(~1.7s) + httpbin 表单提交 `/post`(~4.1s),9/9
- 示例:[browser.example.json](docs/browser.example.json);完整安全边界/限制:[docs/BROWSER.md](docs/BROWSER.md)
- 待续:跨调用持久会话/隔离下载/Mac CUA

## 🩺 诊断 / SourceKit-LSP（N7b）

- 本机 SourceKit-LSP(stdio JSON-RPC):initialize → didOpen → publishDiagnostics;行列转 1-based;超时/关闭清理
- `diagnostics` 只读工具:按工作区 `.swift` 路径诊断(省略则前 8 个已索引文件);路径越界/非 Swift 拒绝;gateway 不暴露
- 自动诊断:工具写入/修改 Swift 后(默认开启,`autoDiagnosticsEnabled`)运行诊断,错误/警告作为 `[自动诊断]` 回填下一轮模型消息并随 transcript 落盘
- 运行台账新增 `diagnostic` 事件(provider/files/errors/warnings),UI stethoscope 图标
- LSP 不可用时静默跳过自动诊断;工具返回可解释错误
- 实测真实 SourceKit-LSP:`Bad.swift` → 1 error(`Cannot convert value of type 'String' to specified type 'Int'`)
- 详细协议/限制/测试:[docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md)

## 🗺️ 仓库地图与符号索引（N7a）

- 增量扫描工作区源码(Swift/Python/TS/JS/Go/Rust/Java/Kotlin/C#/Ruby/PHP/C/C++ 等),提取类型/函数符号与行号
- 动态上下文注入 `[仓库地图]`:语言统计、主要目录、关键符号(类型优先;4000 字符/60 符号预算)
- Context Bill 新增「仓库地图」分项(文件数/token/预览)
- 只读工具 `repo_map`、`symbol_search`(chat/sandbox/full 与 gateway 只读白名单)
- 进程内增量缓存(workspace + 文件 SHA-256);跳过构建/依赖/隐藏/symlink/二进制/大文件;最多 3000 文件
- 启发式正则提取(非 AST/LSP);完整语义/限制与 N7b 计划:[docs/REPO_INDEX.md](docs/REPO_INDEX.md)
- ⏳ N7b 诊断/LSP(SourceKit-LSP/clangd 或命令诊断)待续

## ⏰ 本地 Automations（N6b）

- 设置 → 自动化：全局开关（默认关闭）+ 列表/上次运行/立即运行/重新扫描
- `.hive/automations.json` `enabled=true` 且全局开启才生效
- 触发：`schedule`（5 段 cron，本地时区）、`file`（工作区相对 glob，首轮基线后变化触发）、`gitHook/post-commit`（监听 HEAD 变化，不修改 `.git/hooks`）
- App 运行期间每 15 秒本地 tick；关闭期间不补跑；同一时刻只运行一个
- 执行固定只读：独立 thread、chat 模式、只读工具白名单，不能写文件/跑 shell/改 Git；不递归 hooks
- 运行写 RunRecord + `automations/state-<workspaceHash>.json` lastRuns + `automations/audit.jsonl`
- 示例:[automations.example.json](docs/automations.example.json);完整语义/限制:[docs/AUTOMATIONS.md](docs/AUTOMATIONS.md)

## ⚡ 本地 Hooks（N6a）

默认关闭、双重开关、受控执行:

- 全局开关:设置 → Agent →「启用工作区 Hooks（N6）」(`hooksEnabled` 默认 false)
- 工作区:`.hive/hooks.json` 且 `"enabled": true` 才加载
- 事件:`run.start` / `run.finish` / `run.error` / `tool.after` / `file.write` / `git.commit`
- matcher:工具名 / 工作区相对路径 glob / Git 分支名
- 命令由 N1 `run_command` 执行 → `.hive/policy.json` 白名单 + Seatbelt + 默认禁网;非白名单需审批;危险命令拒绝
- 每次执行写 `hook` 运行事件(`RunEventKind.hook`),审批写 `hook:<id>` approval 事件;不进入模型上下文
- 配置无效 fail-closed 并记 hook 错误事件;hooks 不会递归触发 tool.after
- 示例:[hooks.example.json](docs/hooks.example.json);完整语义/限制:[docs/HOOKS.md](docs/HOOKS.md)
- ⏳ N6b 本地 Automations(cron/文件监听/Git hook 触发器 + 后台执行)待续

## 🔐 安全收尾（N5）

- **网关 Token 入 Keychain**：account `gateway.bearer_token`;旧 `config.gateway.token` 仅迁移;保存/启动/打开网关设置时迁移并清空明文;迁移失败保留旧值并报错不丢 Token
- **DNS pinning**：默认 `http_get` 使用 `curl --resolve host:port:公网IP` 固定连接目标,保留原 host 的 Host/SNI/证书校验;禁环境代理;每个重定向目标重新校验 + 重新解析固定;拒绝 userinfo;不允许 `--insecure`
- **taint 外发守卫**：本轮 `http_get`/`web_search` 成功读取内容后,后续联网请求 `forcePrompt=true`,不复用 10 分钟审批租约,审批 detail/运行台账标注 `taint guard`
- 真实验收:`HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests` → 默认 `HTTPGetTool` 拉取 `https://example.com/` HTTP 200
- 详细边界/限制/测试:[docs/SECURITY_N5.md](docs/SECURITY_N5.md)

## 🌿 Git / PR 工作流（N4）

- 只读:`status` / `diff` / `branches` / `review`(分支、状态、diff stat、提交前检查)免审批
- 本地变更:`branch` 创建/切换、`stage`、`commit`、`worktree` 需审批
- 远端:`push`(非强制)、`pr`(本机 `gh`,不自动 push)始终需明确审批
- 模型可用 `git_workflow` 工具;工作台 →「变更」新增 Git 操作面板(分支/提交/推送/PR 确认)
- 审批事件写入运行台账;从不 force push、不自动提交/推送
- PR 需要 `gh auth login`;先推送 head 分支;缺 gh/未登录给出可操作错误
- 详细参数、审批 subject、限制与测试:[docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md)

## 🧷 文件级 Checkpoint / Rewind（N3）

每一轮 run 自动记录工作区文件变更，独立于 Git:

- run 开始快照文本文件(内容寻址 blob)，结束 diff 出 `added` / `modified` / `deleted`
- 运行日志 → 选中 run →「文件 N」页签查看行级 diff
- 「恢复此文件」「恢复整轮」;默认校验当前 hash,如果文件在本轮之后又被修改,会拒绝恢复;确认框可显式强制覆盖
- 整轮恢复先预检所有文件,有冲突不写入任何文件;截断快照禁用整轮恢复
- 非 Git 工作区可用;自动覆盖 write/edit/run_command/shell 对文本文件的修改
- 保留最近 100 轮(可配置 `checkpointRetentionLimit`),自动清理旧 manifest 与无引用 blob
- 跳过隐藏文件、构建/依赖目录、symlink、二进制与 >1MB 文件;快照上限 3000 文件/8M 字符
- 详细语义、限制与恢复流程:[docs/FILE_CHECKPOINTS.md](docs/FILE_CHECKPOINTS.md)

## 📜 项目规则层级（N2）

工作区里的项目约定会自动进入 Agent 上下文（只读、不执行）:

- 支持 `HIVE.md`、`AGENTS.md`、`CLAUDE.md`，以及 `.hive/rules/**/*.md`
- 目录越深优先级越高；同目录 `.hive/rules/*.md > HIVE.md > AGENTS.md > CLAUDE.md`；子目录规则可覆盖根规则
- 跳过 `.git`/`.build`/`node_modules` 等；指向工作区外的 symlink 规则忽略
- 预算：单文件 12k 字符、24 条、总 32k 字符；超限优先保留高优先级规则
- Context Bill 新增「项目规则」分项（条数/token/来源）；设置 →「规则」可查看、重新扫描、启用/禁用
- 开关 `projectRulesEnabled` 默认开启，旧配置自动兼容
- 详细规则与边界:[docs/PROJECT_RULES.md](docs/PROJECT_RULES.md)

## 🛡️ 工作区命令沙箱（N1）

`sandbox` 模式新增受控工具 `run_command`,不用切到完全控制也能跑测试:

- 策略文件 `.hive/policy.json`:测试/构建/只读检查白名单;删除/提权/网络/发布/push 等默认拒绝;未知命令需审批
- **Seatbelt 沙箱**:默认拒绝网络;写只限工作区、临时目录、构建缓存;`~/.ssh`/Keychains/HIVE 数据等凭据路径读取被拒;环境变量不继承 API Key
- 只接受单一简单命令(无管道/重定向/串联/`$()`);任意 shell 语义仍在完全控制模式 `shell`
- SwiftPM 自动加 `--disable-sandbox`(外层已是 Seatbelt,避免嵌套沙箱被系统拒绝)
- 非零退出/超时会标记工具失败并进入运行台账;审批事件带 `run_command` 标题与 decision
- 详细策略、边界、示例与已知限制:[docs/COMMAND_SANDBOX.md](docs/COMMAND_SANDBOX.md)、[docs/policy.example.json](docs/policy.example.json)
- 真实验收:`HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests` → 默认策略下 `swift test` 通过(约 7.3s,网络 denied)

## 🖥️ 本地模型接入（Ollama）

设置 → 模型 → **本地模型（Ollama）** 可一键接入本机模型,无需 API Key:

- 默认地址 `http://127.0.0.1:11434`,自动调用 `/api/tags` + `/api/show` 发现模型
- 展示参数量、量化、实际 serving 上下文(`serving_context_length` / `num_ctx`)、工具/视觉/思考能力
- 「接入并设为首选」会创建/复用 Ollama 提供商、写入模型并置入 Agent 回退链首位
- 模型能力映射:HIVE 的 `tools` / `vision` 自动标签;支持 qwen4 视觉与 flint 纯文本
- 聊天模型面板现在列出**所有可用模型**(本地零 Key + 已配置 Key 的云模型),选择任意模型即设为首选
- 支持自定义 localhost 端口(也兼容 rec 网关 `http://127.0.0.1:11500/v1` 的 OpenAI 兼容端点;provider 的 Key 会作为 Bearer token)
- 本机实测:`qwen4-35b-a3b:latest`(56.4B, 模型上限 1,048,576,当前 serving 262144, 视觉)与 `flint:latest`(39.8B, 262144 serving ctx, 文本)

真实本机模型 live smoke(默认跳过,显式开启):

```bash
HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests
# 实测:flint 经 AgentLoop 返回「本地接入成功。」,engine=tool-loop,约 14 秒冷启动
```

## 📏 模型上下文自动适配

- 模型名变更时自动匹配已知上下文窗口;`deepseek-flash` / `deepseek-v4` 为 **100,000,000 tokens**。
- 设置 → 模型里可关闭「自动上下文」后手动覆盖窗口。
- 圆环、可用预算、上下文压缩阈值都使用该窗口;100M 下极小占用显示为 `<0.1%`,不再显示误导性的 `0%`。
- 未知模型保留当前窗口;可在模型设置里手动填写。

## 🪟 界面与品牌

- 产品名统一为 **HIVE'S HARNESS**;侧栏字标不再缺 `'s`。
- 隐藏原生窗口标题,红绿灯直接覆盖在侧栏玻璃上,不再显示标题栏产品名。
- macOS 26+ 使用 Apple Liquid Glass;旧系统回退为材质 + 高光 + 边缘折射。
- 同一种工具多次调用会聚合,例如 `http_get ×4` 只算 1 个工具。
- 液态玻璃覆盖侧栏、标题栏、消息气泡、输入区、用量栏、卡片、附件与空状态。

## 📎 对话栏能力

- 左侧回形针上传文件(最多 12 个,单个 30MB),复制到工作区 `uploads/`
- 附件以玻璃胶囊显示,可逐个移除;发送后用户气泡下保留附件卡片
- Agent 通过 `read_file` 读取附件内容
- 底部权限菜单直接切换对话/安全/完全控制
- 右下角切换当前 API 下可用模型,并立即刷新上下文窗口
- 上下文圆环位于底部实用工具区,与模型/权限同一行
- 助手回复支持管道表格,横向滚动,表头/单元格自动对齐
- 模型弹出面板内用 5 档粗滑块选择推理强度(关闭/低/中/高/极高)
- 滑杆为加厚的能量轨道,含流光、呼吸光晕、漂浮粒子与彗尾
- 档位节点与底部文字使用同一组坐标,严格对齐
- 已选区域左侧从滑块头喷出粒子;等级越高,喷溅数量、距离和速度越大
- 等级越高,彗尾越长、颜色越强:青 → 琥珀 → 橙 → 粉紫
- **真实生效**:DeepSeek 会发送 `thinking {type}` 与 `reasoning_effort`;工具调用轮次会回传 `reasoning_content`,避免带 tools 时 400
- DeepSeek 的 `medium` 由服务端映射为 high;`max` 发送 `max`;OpenAI 兼容模型的 `max` 发送 high
- 档位越高,左侧喷溅与彗尾越强;高级别不再绘制环状光晕

## 🖥️ 产物预览与对话轨

- Agent 交付文件后,消息下方显示玻璃产物卡片
- 顶部「预览」按钮可随时弹出当前会话产物菜单,或从本地选择文件
- 点击默认在右侧边栏打开:
  - HTML:内置 WKWebView
  - PDF / Office / 图片:内置 QuickLook
  - 文本 / 代码:内置文本查看器
- 设置 → 产物可为每种类型选择:
  - 右侧边栏
  - 独立窗口
  - 系统默认应用
- 对话左侧显示 DSH 风格短横线缩略轨,避开右侧滚动条;固定间距、悬停右侧摘要、点击跳转
- 跳到某一轮后高亮该轮,而不是始终高亮最新轮次
- 上滑超过 160pt 时,消息区右上角出现“回到最新对话”按钮
- 输入栏发送按钮与附件/权限/模型控件同一底部行
- 消息区滚动条使用 overlay 模式并自动隐藏,不再遮挡缩略轨
- 悬停缩略线时用 popover 展示右侧摘要卡,指针移入卡片不会立即消失
- 跳转使用滚动请求 nonce + `scrollPosition`,连续点击同一轮也会重新定位

## 🎛️ 外观与侧栏

设置 → 外观:

- 主题:跟随系统 / 浅色 / 深色
- 液态玻璃强度:0–100% 无级滑动,默认 55%(接近 Apple 桌面卡片)
- 深色模式自动降低白色高光、增加暗色底,避免玻璃过亮影响阅读
- 实时玻璃预览;正文保持不透明,只调整背景玻璃、高光、边缘折射和阴影
- 侧栏宽度 200–360pt;也可直接拖侧栏右边缘,自动保存
- 可开关底部 Token 用量栏(token/缓存/轮数/工具调用统计)
- 「恢复默认外观」一键重置

## 🗂️ 会话管理

侧栏每个会话右侧的 `⋯`:

- **重命名**:标题持久化,后续对话不会被自动标题覆盖
- **归档**:移出主列表,数据保留;侧栏「已归档」可展开、恢复或删除
- **删除**:二次确认,同时清理聊天记录、任务计划、上下文和运行记录
- 归档/删除当前会话时,自动切换到下一个会话;没有则新建
- **新建但未发送消息的空白会话只存在于内存,不写入历史**;发送第一条消息时才落库

## ⚡ 缓存优化

- 系统提示拆为**稳定前缀**(人格/模式/工具规则)与**动态上下文**(记忆/计划/技能索引)
- 动态上下文插在当前用户消息之前,稳定系统 + 更早历史可作为可复用前缀
- 工具选择基于整段用户历史,避免每轮工具列表变化导致前缀缓存失效
- 兼容 DeepSeek `prompt_cache_hit_tokens` / `prompt_cache_miss_tokens` 与 OpenAI `cached_tokens`
- 用量栏缓存百分比只显示一个 `%`

## 📊 Microsoft Office

Agent 已接入本机 Microsoft Office(Word / Excel / PowerPoint 16+):

- `office_read`:读取 docx 文本、xlsx 首个工作表 CSV、pptx 幻灯片文本
- `office_create`:
  - `docx`:传 `text`
  - `xlsx`:传 `rows` 二维数组
  - `pptx`:传 `slides [{title, body}]`
- `office_export_pdf`:Word/Excel/PowerPoint 导出 PDF
- 仅完全控制模式可用,执行前审批
- 首次使用会请求 macOS 自动化权限;允许后由稳定签名保留
- 文件会作为产物回到聊天,可点击预览

前提:本机安装 Microsoft Word / Excel / PowerPoint。未安装时工具返回明确错误。


### 预测任务面板（UX-1 自适应）

- Agent 用 `todowrite` 预测接下来几轮的步骤;每个任务可带 `round`(1=本轮,2=下一轮,3=再下一轮)。
- **不再常驻占顶部**:无任务/全部完成或取消且空闲时隐藏;有 `pending`/`inProgress` 任务时在**消息区右上角**显示一个小胶囊(进度 + 当前焦点);点击胶囊展开紧凑悬浮卡片。
- 展开卡片固定窄宽 336pt;1–2 个任务自适应高度,>2 个任务内部滚动(最大 208pt);不挤占正文/输入框布局;收起后变回胶囊。
- Header 右侧 `checklist.badge.plus` 可随时快速添加任务(内容 + 本轮/下一轮/后续);添加后胶囊出现;Agent 仍可通过 `todowrite` 自动写计划。
- 保留:行内编辑/状态/优先级/轮次/上下移/删除、全部完成/取消、归档、revision 冲突提示;运行中可编辑;`origin=user` 保护与 `expectedRevision` 冲突合并不变。
- 成功结束一回合后自动滚动:round 2→1、3→2;已完成/已取消项持久化到归档区;失败/取消的回合不滚动。
- 团队面板任务状态仍回写 TaskPlan;胶囊/卡片展示同一份计划。
- 旧 task plan JSON 兼容;详细设计与限制:[docs/TASK_PANEL_UX.md](docs/TASK_PANEL_UX.md)

## 🧰 原生工具集

- **文件检索**:`glob` 按模式找文件,`grep` 按正则搜内容
- **精确编辑**:`edit_file` 做 old/new 精确替换,避免整文件重写
- **Shell**:`shell` 执行测试、构建、git、包管理器;仅完全控制模式 + 审批
- **联网**:`http_get` 支持 GET/POST/PUT/PATCH/DELETE、headers、body;`web_search` 搜索公开网页
- **文档**:`read_pdf` 提取 PDF 文本,按页返回
- **代码/工作区**:`read_file`、`write_file`、`list_dir`
- **记忆/计划**:`search_memory`、`add_memory`、`todowrite`、`todoread`;预测任务面板支持轮次分组与 revision 合并
- **技能/插件**:`list_skills`、`run_skill`、`create_plugin`
- **子代理**:`run_subagent`、`run_subagent_cluster`、`spawn_background_task`
- **MCP**:启用的服务器工具动态注册为 `mcp__<server>__<tool>`

### 模式边界

| 模式 | 可用范围 |
|---|---|
| 对话 | 只读文件、glob/grep、PDF、记忆、计划、技能、提问 |
| 安全 | 增加工作区内 `write_file`/`edit_file`、`create_plugin` |
| 完全控制 | 增加 `http_get`/`web_search`、`shell`、`run_local_agent`、MCP;外部执行/写入需审批 |

## 🧰 工具调度

- **按问题选工具**:天气只暴露 `http_get`;代码任务才暴露 `write_file`;插件/调研/CLI 各自按关键词启用。无匹配时回退全部工具,避免误伤。
- **多工具调用**:一次模型响应可以返回多个工具调用,全部执行后继续对话;不会因单次多工具而结束。
- **默认 12 轮**:可在设置 → Agent 调到 40;旧配置的 6 会自动迁移为 12。
- **到上限自动总结**:达到轮次上限后追加一次无工具模型调用,输出已完成/剩余工作,而不是硬停止。

## 🧑‍🤝‍🧑 子代理 / 后台任务 / 集群

- `run_subagent`:启动一个只读子代理(独立线程/上下文),等待结果后由主 Agent 汇总。
- `run_subagent_cluster`:2–4 个子代理并行运行,适合多视角审查、并行调研。
- `spawn_background_task`:后台运行长任务,立即返回任务 id;侧边栏「后台任务」查看状态、结果、取消。
- 子代理不会递归创建子代理,也没有外部执行权限;避免失控。
- 后台任务保存在本机 SQLite；重启后未完成任务标记为「已中断」，可手动重试，不会自动续跑消耗 API。

## 🧾 代码变更浮窗

`write_file` 返回写入前后快照;聊天底部显示:

```text
📄 1 个文件  +12  −3
```

悬停打开行级 diff(新增/删除/上下文),点击徽章固定或关闭。

## 🔐 权限与签名(重要)

macOS 的文档目录 TCC 与钥匙串 ACL 都绑定 **App 的代码签名身份**。之前 `.app` 使用 ad-hoc 签名,每次重建哈希都变,macOS 会把新构建当成另一个 App,所以“始终允许”不会继承。

一次性修复:

```bash
scripts/setup_signing.sh
scripts/make_app.sh
open build/HiveHarness.app
```

- `setup_signing.sh` 创建本机自签名身份 `HIVE's Harness Local Signing`
- 私钥/证书保存在 `~/Library/Application Support/HiveHarness/signing/`,权限 600,不进入仓库
- 之后每次 `make_app.sh` 都用同一身份签名
- 首次访问文档目录和钥匙串时各点一次“始终允许”,后续重启/重建不再重复
- 更换签名身份后,系统会要求重新授权一次;数据本身不变

## 🛠️ 首次使用

1. 打开 App → 设置 → 模型,填写 Base URL、模型名与 API Key(Keychain 存储)。
2. 选择人格与工作模式:
   - **对话**:只读工具。
   - **安全**:只能写工作区。
   - **完全控制**:外部写入/执行需要审批。
3. 在聊天中直接提问;需要工具时会显示审批条。
4. 顶栏可打开插件市场、工作台、运行日志。

## 📂 数据位置

| 内容 | 路径 |
|---|---|
| 数据库(对话/记忆/检查点/运行日志) | `~/Library/Application Support/HiveHarness/agent.db` |
| 配置文件 | `~/Library/Application Support/HiveHarness/config.json` |
| 工作区 | `~/Documents/HiveHarness/` |
| 用户人格 | `~/Documents/HiveHarness/personas/<id>.json` |
| MCP 配置 | `~/Documents/HiveHarness/mcp/servers.json` |
| 用户技能 | `~/Documents/HiveHarness/skills/<id>/SKILL.md` |
| 技能提案 | `~/Documents/HiveHarness/skills/_proposals/<id>.json` |
| 技能用量 | `~/Documents/HiveHarness/skills/.usage.json` |
| 归档技能 | `~/Documents/HiveHarness/skills/_archive/<id>/` |
| 技能历史版本 | `~/Documents/HiveHarness/skills/_versions/<id>/<timestamp>/` |
| 技能操作审计 | `~/Documents/HiveHarness/skills/_ledger.jsonl` |
| 插件工坊项目 | `~/Documents/HiveHarness/plugin-studio/<id>/` |
| API Key | 钥匙串(`com.hiveharness.app`) |

首次启动会自动迁移旧 `ShizukuClaw` 数据目录与钥匙串项。

## 🔌 MCP 配置

`~/Documents/HiveHarness/mcp/servers.json`:

```json
{
  "mcpServers": {
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-filesystem", "/tmp"],
      "disabled": false
    }
  }
}
```

支持 stdio 与 Streamable HTTP;也兼容 Claude / VS Code 的 `{"mcpServers": {...}}` 对象格式。`mcp__<server>__<tool>` 仅在完全控制模式 + 审批后执行。

## 🧪 插件工坊(声明式)

顶栏 🏪 → **插件工坊**,不需要写 Swift/JS,直接声明插件包含什么:

```text
plugin-studio/<id>/
├── plugin.json          # 清单:名称/版本/作者/skills/MCP
├── README.md
└── skills/<id>/SKILL.md # 工作流
```

- 模板:**技能包**、**MCP 连接器**、**技能 + MCP**
- 编辑 `plugin.json` / `SKILL.md` → **校验** → **安装** → **导出 `.hiveplugin.json`**
- 安装时只写 `SKILL.md` 与 MCP 配置;MCP 默认停用,必须人工审查
- `commands` / `hooks` 仅兼容展示,不执行;插件中的脚本不会运行
- 支持本地导入 `.hiveplugin.json`,可分享给其他人

### 兼容层

| 输入 | 支持 |
|---|---|
| HIVE `plugin.json` | ✅ 原生 |
| Claude `.claude-plugin/plugin.json` | ✅ 解析 author 对象、skills、mcpServers |
| Claude `marketplace.json` | ✅ 展开子插件 |
| MCP `mcp.json` / `.mcp.json` / `server.json` | ✅ |
| Claude/VS Code `mcpServers` 对象 | ✅ 自动转换 |
| GitHub repo / `tree` / `blob` / `raw` 链接 | ✅ 自动限定子目录 |
| 直链 `.hiveplugin.json` | ✅ 下载、预览、安装技能 + MCP |
| GitLab / Gitee 仓库链接 | ✅ 链接导入 + tree/raw 安装 |
| npm 声明式包（unpkg） | ✅ 只读 package.json/文件,不执行 install 脚本 |
| DSH bundle 内声明式 SKILL/MCP | ✅ 扫描安装,忽略 Cordis/TS 代码 |
| DSH market `index.json` | ⏳ 暂不解析 |
| ModelScope skills 链接 | ✅ |
| DSH Cordis/TypeScript 代码插件 | ⏳ 不执行;可读取声明式资产,不运行 Cordis |

> DSH 的 Creator mode 本质是 Cordis/TypeScript 代码插件(见 [DSH Plugins](https://github.com/deepseek-ai/deepseek-harness));直接执行第三方代码不适合本地 Swift Agent。HIVE 工坊只生成可审计的声明式插件,这是有意取舍。

设计参考:[DSH plugin market](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/user/guide/plugin-market.md)、[DSH bundle publish](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/user/develop/basic/publish.md)、[Claude plugin reference](https://code.claude.com/docs/en/plugins-reference)、[Vercel Agent Plugins](https://vercel.com/blog/introducing-agent-plugins)、[MCP Registry server.json](https://github.com/modelcontextprotocol/registry)。

## 🏪 插件市场 / 自进化 / 运行日志

- **插件市场**:顶栏 🏪 → 搜索或切换 GitHub / 魔搭 / 内置;支持粘贴链接导入、Claude `marketplace.json` 展开、子目录/多技能包安装、MCP 清单预检、Git blob/Sha256 校验、来源清单、单个/批量更新。
- **安装后 Agent 能调用**:安装的 `SKILL.md` 会进入 `list_skills`/`run_skill`;随包 MCP 默认停用,需在设置 → MCP 启用并重载。
- **GitHub 配额**:右上角钥匙按钮可保存 Token(未认证仅 60 次/时,Token 5000 次/时),Token 惰性从钥匙串装载,无需重启后重填。
- **限流降级**:已导入的 GitHub 仓库在 API 限流时改用 `codeload.github.com` zip 安装,不消耗 API 配额;搜索仍建议配置 Token。
- **自进化**:每 10 次工具迭代触发一次反思;优先 patch 现有技能;60 字描述、24k 正文上限、风险模式扫描;人工批准后启用;使用计数与 30 天归档;版本备份/回滚。
- **运行日志**:顶栏 🕘 → 模型、工具、审批、上下文压缩事件;支持单步/播放回放(纯展示,不重复执行副作用)与 JSON 导出。

## 📂 目录结构

```text
SCALW_APPLE/
├── Package.swift
├── Sources/
│   ├── HiveHarnessCore/          # 共享引擎库
│   │   ├── Agent/                # AgentLoop、任务计划、上下文、运行日志
│   │   ├── Config/               # AppConfig、Keychain、模型注册表
│   │   ├── LLM/                  # OpenAI 兼容 / Ollama 客户端
│   │   ├── Storage/              # SQLite 存储
│   │   ├── Tools/                # 工具注册表与内置工具
│   │   ├── Persona/              # 人格模型与仓库
│   │   ├── MCP/                  # MCP 客户端与注册表
│   │   ├── Skills/               # 技能仓库、自进化、工具
│   │   ├── Marketplace/          # 多源市场、安装器、校验
│   │   ├── Gateway/              # 本地 OpenAI 兼容网关
│   │   └── Workbench/            # 文件 / Git / Shell
│   └── HiveHarness/              # macOS SwiftUI App
├── Tests/HiveHarnessCoreTests/   # 单元测试
└── scripts/                      # 测试 / 构建 / 打包 / 发布
```

## ✅ 验证

```bash
./scripts/test.sh
# 393 tests in 79 suites passed
```

## 🔄 与旧版的关系

- Python 原版:[windbreake/ShizukuAgent](https://github.com/windbreake/ShizukuAgent)
- 旧 Swift 仓库:`windbreake/ShizukuClaw`(仅存档)
- 当前仓库:`JohnWick6999/HIVEs-Harness`

## 📄 许可证

GPL-3.0。
