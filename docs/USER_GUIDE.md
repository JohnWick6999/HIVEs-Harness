# HIVE's Harness 用户指南（首个 Beta）

> 适用版本：**v0.1.0-beta.1（Beta 1）** ｜ 文档更新：2026-12-26 ｜ 平台：macOS 14+
>
> 本文是 Beta 1 的**完整离线手册**，覆盖安装、配置、日常操作、团队、成本、隐私、备份与排错。设置 → 帮助里的**内置帮助**是可搜索的简明版，两者关系见[第 15 节](#help-consistency)。
> Release：[v0.1.0-beta.1](https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1) ｜ 仓库：[JohnWick6999/HIVEs-Harness](https://github.com/JohnWick6999/HIVEs-Harness) ｜ 功能全表：[README](../README.md) · [docs/FEATURES.md](FEATURES.md)
>
> 语言：**中文** ｜ [English README](../README.en.md) ｜ [English HTML Help](https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html) ｜ [中文 HTML 帮助](https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html)

**30 秒上手**：打开 App → 设置 → 模型（填 API Key，或接入本机 Ollama）→ 回到聊天输入任务 → 在审批条选择允许 → 右侧「预览」查看产物。新用户建议先读第 2、3、5 节；遇到问题直接跳[第 12 节](#faq)。

<a id="toc"></a>
## 目录

| # | 章节 | 你会在这里找到 |
|---|---|---|
| 1 | [这是什么](#what) | 定位、适合谁、Beta 边界 |
| 2 | [安装与首次启动](#install) | Release 下载、源码构建、首次启动、数据位置 |
| 3 | [模型与 API Key 配置](#models) | Provider、Ollama、回退链、上下文/推理、Key 安全 |
| 4 | [主界面导览](#ui) | 侧栏、头部、对话轮次轨、输入区、预览、状态条 |
| 5 | [日常操作](#daily) | 会话、附件、审批/沙箱、检查点、运行日志、产物、任务看板 |
| 6 | [成本与预算](#cost) | 设置→成本、暂停/COST-2 自动降级、账本与成本门禁 |
| 7 | [团队（worktree 并行 Agent）](#team) | 创建、并发、暂停/恢复/取消、审查/合并、清理限制 |
| 8 | [设置项速查](#settings) | 常用 11 项（含本地账号）+ 开发者选项 7 项（默认折叠）逐页说明 |
| 9 | [进阶与开发者功能](#advanced) | 规则、Hooks、自动化、产物台账、供应链、MCP、技能、网关、浏览器、诊断、Eval、trace、隔离测试 |
| 10 | [隐私与安全](#privacy) | 本地数据、Keychain、发送边界、审批、未做事项 |
| 11 | [备份、恢复、卸载与升级](#backup) | 手动备份、恢复、升级、卸载步骤 |
| 12 | [常见问题与故障排查](#faq) | 无 Key 回退、模型不可用、worktree、成本未定价等 |
| 13 | [命令速查](#commands) | `hive` 全子命令、`HiveHarnessEval`、后台/端口信息 |
| 14 | [反馈、已知限制与后续路线](#feedback) | 反馈方式、Beta 限制摘要、路线 |
| 15 | [帮助文档与设置→帮助的一致性](#help-consistency) | 内置帮助与本文的差异、维护约定 |
| 16 | [首次启动引导、本地账号与条款确认](#onboarding-local) | 引导步骤、可跳过本地账号、设置快照/重装恢复、使用条款与隐私说明 |

<a id="what"></a>
## 1. 这是什么

**HIVE's Harness** 是一个本地优先的 macOS 原生 Agent（SwiftUI + Swift Concurrency，零第三方依赖，代码名 `HiveHarness`）。它把多模型对话、工具调用、任务计划、文件级检查点、长期记忆、技能、MCP、worktree 并行团队、成本账本与运行审计放进同一个本机 App。

- **本地优先**：会话、任务计划、运行日志、记忆、产物台账都在本机；API Key 只存 macOS 钥匙串；只有调用模型或你批准的联网工具时数据才离开本机。
- **可审计**：每次运行记录模型、工具、审批、压缩、诊断、Hook、成本事件；可回放、可导出 OTLP/JSONL trace。
- **可控执行**：三种权限模式 + 审批 + Seatbelt 命令沙箱 + 文件级检查点 + Git 审批；默认不开放宿主机 Shell。
- **不是云 IDE**：没有账号体系、云同步或内置托管模型；模型费用由你自己的 Key 与供应商结算。

**适合谁**：想让 Agent 读写本地项目、跑测试、查资料、做文档，同时希望数据留在本机、每一步可审查的 macOS 用户；写 Swift 的开发者（诊断与仓库地图对 Swift 最完整）；愿意花 10 分钟配置模型与预算的进阶用户。

**不太适合**：需要开箱即用的多端同步、移动端、团队账号/权限管理，或希望 Agent 直接控制桌面 App（Mac CUA 未实现）的用户。

**Beta 1 边界**：功能完整、边界明确、仍在打磨的公开测试版；不承诺生产级 SLA、长期数据格式兼容或自动更新。升级/换机前请按第 11 节备份。

| 可以依赖 | 需要按本文使用并留意限制 | Beta 1 未提供 |
|---|---|---|
| 流式对话、多模型回退、工具与审批、任务面板、检查点、运行日志、产物预览、记忆、人格、成本账本 | 团队、成本自动降级、Hooks、Automations、受控浏览器、MCP、网关、CLI、Eval、产物台账、供应链 | Mac CUA（控制本机 App / 屏幕录制 / 辅助功能）、自动更新、云同步、多工作区切换 UI、停止生成按钮、全局搜索/命令面板、本地数据库加密、第三方安全审计 |

<a id="install"></a>
## 2. 安装与首次启动

### 2.1 系统要求与获取方式

| 方式 | 要求 | 说明 |
|---|---|---|
| GitHub Release 预构建包（推荐） | macOS 14+，Apple Silicon（arm64） | 在 [v0.1.0-beta.1 Release](https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1) 下载 `HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip`（文件名与 SHA256 以 Release 页实际为准） |
| 从源码构建 | macOS 14+；Xcode 27.1 或可编译 Swift 6.2 的完整工具链（开发环境 Swift 6.4） | 零第三方依赖；需已同意 Xcode 许可；Intel 机器未提供预构建包，请从源码构建 |

**装 Release 包**：解压 zip → 把 `HiveHarness.app` 拖入「应用程序」→ 首次打开。Beta 构建**未经过 Apple 公证**（也未用 Developer ID 签名）：若系统提示无法验证开发者，确认来源并核对 SHA256 后，在 Finder 中右键 App →「打开」；确认被隔离且信任来源时可执行 `xattr -dr com.apple.quarantine /Applications/HiveHarness.app`。校验：`shasum -a 256 <下载的 zip>` 与 Release 说明对照。若 Release 暂未附构建产物，请从源码构建。

**从源码构建**（仓库根目录执行）：

```bash
git clone https://github.com/JohnWick6999/HIVEs-Harness.git
cd HIVEs-Harness
./scripts/setup_signing.sh     # 可选但推荐：创建本地稳定签名身份，避免重建后反复授权
./scripts/make_app.sh          # → build/HiveHarness.app（已含资源 bundle）
open build/HiveHarness.app
# 仅开发：./scripts/build.sh && swift run HiveHarness；二进制在 .build/debug/（见第 13 节）
# 测试：./scripts/test.sh（自动选择完整 Xcode 工具链）
```

`setup_signing.sh` 创建**仅用于本机**的自签名身份 `HIVE's Harness Local Signing`（私钥/证书在 `~/Library/Application Support/HiveHarness/signing/`，不进入仓库）；`make_app.sh` 优先用它签名，找不到才退回 ad-hoc。它不是 Developer ID，也不代表公证；但它能让文档目录/钥匙串的「始终允许」跨重建保留。不要提交 `build/` 或签名文件。

### 2.2 首次启动会做什么

1. 创建数据目录 `~/Library/Application Support/HiveHarness/` 与工作区 `~/Documents/HiveHarness/`；若检测到旧 `ShizukuClaw` 数据目录且新目录不存在，会复制旧数据；**旧版钥匙串项不会在启动时自动迁移**，需要时在「设置 → 模型」重新填 Key。
2. 加载 `config.json`、打开 SQLite `agent.db`；上次异常退出遗留的 `running` 运行会标为 `interrupted`。
3. **没有引导向导**。先到「设置 → 模型」配置模型或本机 Ollama，再开始对话；首次访问文档目录、钥匙串会触发 macOS 提示，Office 工具首次使用才请求自动化权限。

| 可能出现的系统权限 | 何时出现 | 怎么处理 |
|---|---|---|
| 访问「文稿」文件夹 | 首次读写 `~/Documents/HiveHarness` | 允许；否则无法建工作区（`NSDocumentsFolderUsageDescription` 已声明） |
| 钥匙串访问 | 首次保存/读取 API Key、网关 Token 等 | 允许；用稳定签名后可选「始终允许」，重建不再反复弹 |
| 自动化（Apple Events） | 首次使用 `office_read/create/export_pdf` | 允许；需本机安装 Microsoft Office 16+ |
| 屏幕录制 / 辅助功能 | **不会出现**：Beta 1 未实现 Mac CUA | 不需要授予；详见 12 节 |

**默认值**：工作模式「安全」（sandbox）、默认人格 `assistant`、最大工具轮数 12、主动提问「平衡」、推理强度「中」、自动诊断开、项目规则开、技能提案开；Hooks / Automations / 受控浏览器 / 成本保护 / 网关默认**关闭**。

### 2.3 必须知道的几个位置

| 内容 | 位置 |
|---|---|
| App 数据目录 | `~/Library/Application Support/HiveHarness/`（`agent.db`、`config.json`、`costs/`、`checkpoints/`、`artifacts/`、`teams/`、`automations/`、`supplychain/`、`evals/` 等） |
| App 工作区 | `~/Documents/HiveHarness/`（侧栏「工作区」点击在 Finder 打开）；Beta 1 的 App **没有切换工作区 UI**，CLI 用 `--workspace` 指定其他目录 |
| 工作区内配置 | `~/Documents/HiveHarness/.hive/`（`policy.json`、`hooks.json`、`automations.json`、`browser.json`）、`skills/`、`mcp/servers.json`、`personas/`、`plugin-studio/`、`uploads/`、`.hive/worktrees/` |
| API Key / Token | 仅 macOS 钥匙串（service `com.hiveharness.app`），**不写入** `config.json` 或工作区 |

> 测试/QA 隔离用的环境变量见 9.10；普通使用无需设置。

<a id="models"></a>
## 3. 模型与 API Key 配置

### 3.1 选择接入方式

| 方式 | 是否要 Key | 适用 |
|---|---|---|
| 云端 Provider（OpenAI 兼容 / Anthropic 兼容 / Responses） | 要 | DeepSeek、OpenAI、中转型端点 |
| 本机 Ollama | 不要 | 离线、隐私、零 API 成本；需本机已装 Ollama 并有模型 |
| 本地回退 `local-fallback` | 不要 | 没有任何可用候选时的兜底回复（**不是真实模型回答**） |

### 3.2 配置云端模型（设置 → 模型）

1. **提供商 → 添加**：填名称、端点类型「OpenAI 兼容」、Base URL（API 根地址，不要手动拼 `/chat/completions`）、启用开关；在 **API Key** 填 Key（SecureField，只进钥匙串）；选 **API 协议**。
2. **模型 → 添加**：选提供商，填「展示名」与真实「模型名」（发给 API 的 `model` ID，如 `deepseek-chat`），设启用、自动上下文/窗口、输出 token、能力标签（工具 / 视觉 / 仅辅助）。
3. 在 **Agent 回退链** 用「加入模型」按优先级加入（上移/下移/移除）。这就是默认模型组，Agent 按顺序调用。
4. 点右上角 **保存**。回到聊天，底部模型面板选任意可用模型即设为首选，也可随时调推理强度。

| 常见端点 | Base URL | API 协议 |
|---|---|---|
| DeepSeek Chat | `https://api.deepseek.com` | Chat Completions（默认） |
| DeepSeek Responses | `https://api.deepseek.com` | Responses |
| DeepSeek Anthropic | `https://api.deepseek.com/anthropic` | Anthropic Messages |
| OpenAI | `https://api.openai.com/v1` | Chat Completions（示例，按账户实际） |
| 本机 Ollama | `http://127.0.0.1:11434` | 自动按 Chat Completions（Ollama 只支持此格式） |

> 「OpenAI 兼容」是端点/鉴权类型，不是响应格式；三种协议请求体/流式事件不同。一个 Provider 只能选一种协议；要同时用 Chat 与 Responses 就建两个 Provider。改完协议或 Key 必须保存。

**Ollama 一键接入**：「设置 → 模型 → 本地模型（Ollama）」→ 默认地址 `http://127.0.0.1:11434`（可改本机端口）→「扫描本机」→ 选模型「接入并设为首选」。App 调用 `/api/tags`、`/api/show`，展示参数量、量化、实际 serving 上下文与工具/视觉/思考能力；接入会创建/复用 Ollama 提供商并加入回退链首位。也兼容 `http://127.0.0.1:11500/v1` 这类本地 OpenAI 兼容端点（Key 作为 Bearer token）。

### 3.3 回退链、上下文与推理

- **回退链（默认模型组）**：按顺序调用；**模型请求失败**（网络、限流、HTTP 错误）时自动换下一个；**工具调用失败不切换模型**，作为工具结果回填。链中模型全部禁用/无 Key 时退化到 `local-fallback`。没有 Key 时会看到「未配置主模型 API Key…」之类提示，这不是模型回答。配置层支持 `modelGroups`，但 Beta 1 设置界面只编辑默认 Agent 模型组（界面称「Agent 回退链」），没有多组管理 UI。
- **上下文**：每个模型可开「自动上下文」，按模型名匹配已知窗口（如 `deepseek-flash` / `deepseek-v4` 识别为 100M），也可关闭自动并手填窗口；「输出」是单次生成上限，两者不要混淆。用量达可用预算 **85%** 时自动压缩早期历史（保留最近两轮，生成交接摘要），仍超时再节选超长工具结果。底部圆环优先显示上次请求的真实 prompt token，缺失时才用本地估算；点开看 **Context Bill**（系统提示、项目规则、记忆与收据、技能索引、任务计划、仓库地图、摘要、历史、工具结果、工具定义等分项）。原始历史仍完整保存在本地。
- **推理强度**：底部模型面板 5 档（关闭 / 低 / 中 / 高 / 极高）。DeepSeek 发送 `thinking` 与 `reasoning_effort`（`中` 由服务端映射为 high，`极高` 发 `max`）；OpenAI 兼容模型的「极高」发 high；关闭则不发送。

### 3.4 Key 安全与常见坑

- **只把 Key 填进 Provider 的 API Key 字段**；填进「模型名」会被检测并提示/拒绝。`config.json` 里不应出现 `sk-` 开头的值。文档、截图、Issue、提示词、附件、浏览器输入框里都不要放真实 Key；示例一律用 `sk-xxxxxxxx` 这类占位符。工具 trace 会记录原始参数，`browser_interact` 的输入文本同样会进运行台账。
- 钥匙串条目按 Apple 签名身份授权；换签名/换机器可能要重新输入 Key。网关 Token、GitHub Token、供应链签名私钥同样在钥匙串。代码贡献者：提交前运行 `./scripts/check_secrets.sh` 与 `./scripts/check_secrets.sh --history`；可 `./scripts/install_git_hooks.sh` 安装 pre-commit/pre-push 扫描；CI 也做全历史扫描。

<a id="ui"></a>
## 4. 主界面导览

主窗口是单一聊天工作区，右侧可按需展开 430pt 产物预览面板；以下按屏幕位置说明。

| 区域 | 位置 | 作用与要点 |
|---|---|---|
| 侧栏 | 左侧（200–360pt，可拖右边缘或折叠为 64pt 图标栏，宽度自动保存） | 品牌与折叠、**新会话**、**工作区**（点击在 Finder 打开 `~/Documents/HiveHarness`）、**会话**列表与「已归档」、**功能**入口（插件市场 / 工作台 / 运行日志 / 后台任务）、底部头像与用户名 → **设置** |
| 头部 | 顶部 | 左：**人格**下拉（切换后侧栏会话、记忆、运行日志按该人格显示）、**会话菜单**（新建 / 分叉当前会话 / 撤销上一轮 / 清空当前会话 / 删除当前会话）；右：**任务看板**（checklist 图标；有任务时显示 `done/total` 进度，无任务时显示「任务」）、**预览**、思考中指示 |
| 消息区 | 中央 | 用户气泡右对齐、助手带 HIVE 标识与 Markdown（代码块可复制、表格横向滚动）；工具轨迹、审批结果、文件变更浮窗与产物卡片内联展示；空状态四张任务引导卡（点击只填输入框，不直接发送） |
| 对话轮次轨 | 消息区左缘 | 短横线缩略轨；悬停显示该轮摘要，点击跳到并高亮该轮；滚动时自动定位当前可见轮，滚到底重新定位最新轮；上滑超过 160pt 出现「回到最新对话」 |
| 任务看板 | 头部右侧「任务」→ popover | 点击打开 336pt 紧凑任务看板（>2 个可见任务内部滚动，最高 208pt）；已取消任务不展示、不计入进度；可添加/编辑/批量完成或取消/查看归档。详见 5.8 |
| 输入区 | 底部 | 输入框（`Enter` 发送、`Shift+Enter` 换行；忙碌时禁用并显示进度）、回形针附件、**工作模式**菜单（对话 / 安全 / 完全控制）、上下文圆环、**模型与推理**面板、发送按钮；下方提示字数 |
| 审批 / 提问条 | 输入区上方 | 工具审批（拒绝 / 允许 10 分钟 / 允许一次）或 `ask_user` 澄清卡（多问题向导，可上一步/下一步/跳过） |
| AI 用量条 | 最底部（设置 → 外观可关） | 总 token、缓存命中、本次 token、模型轮数、运行次数；`ⓘ` 明细、菜单「复制统计 / 清零当前会话统计」；按会话存本地 SQLite |
| 产物预览 | 右侧 430pt 面板 | 由「预览」或产物卡片打开；可按类型选择右侧边栏 / 独立窗口 / 系统默认应用；详见 5.6 |
| 菜单栏 | 屏幕顶部六边形图标 | 「快速提问…」输入后回车即发送并打开主窗口；打开主窗口、刷新当前人格历史、清空当前对话、退出 |

<a id="daily"></a>
## 5. 日常操作

### 5.1 会话：新建、分叉、撤销、归档

- **新建与发送**：侧栏「新会话」或会话菜单；空白草稿只在内存中，**发送第一条消息才落库**，切走即丢弃。`Enter` 发送；发送后输入框和发送按钮禁用直到本轮结束。Beta 1 **没有「停止生成」按钮**；可拒绝审批或等本轮结束；卡死时退出重开 App（遗留 `running` 标为 `interrupted`，已落盘内容保留）。
- **会话菜单**（头部）：分叉当前会话（复制消息到新会话，不带任务计划与上下文统计）；撤销上一轮（删除最后一条用户消息及其后内容，把该条文本回填输入框，同时清空该会话任务计划与上下文）；清空当前会话（清消息、计划、上下文、用量统计，保留运行记录）；删除当前会话。侧栏会话的 `⋯` 还有：重命名（持久化，不再被自动标题覆盖）、归档（保留数据，可在「已归档」恢复/删除）、删除（二次确认；清聊天记录、任务计划、上下文与运行记录）。
- **人格隔离**：会话、任务计划、记忆、运行日志、用量统计都按当前人格分开；切换头部人格等于切换一整套上下文（文件工作区仍相同）。

### 5.2 发送消息、附件与主动澄清

- **附件**：回形针选择文件；一次最多 **12 个**、单个 ≤ **30MB**；复制到 `~/Documents/HiveHarness/uploads/<短id>-<原名>`，发送时把路径清单附在消息末尾，Agent 用 `read_file` 读取；超限文件被跳过并提示。
- **图片注意**：Beta 1 的附件流程是「路径清单 + 工具读取」，**不会把图片自动编码为视觉输入**；不要让 Agent 依赖附件读截图/图片。文本用 `read_file`；PDF 用 `read_pdf`（各模式只读可用）；Office 文档用 `office_read`（需完全控制 + 审批 + 已装 Office）。
- **主动澄清（`ask_user`）**：信息不足时 Agent 真正暂停工具循环，在输入区上方弹问题卡（一次 2–4 问，可回退、保留选择、标推荐项、自由补充、一键跳过）；回答作为工具结果回填后才继续。偏好设在「设置 → Agent → 主动提问」：关闭 / 平衡（默认）/ 积极。跳过意味着模型采用最保守可逆方案并说明假设。问答写入运行日志「问答」页签。网关不暴露 `ask_user`，避免外部调用挂起；审批与提问等待超时分别约 5 分钟 / 10 分钟。

### 5.3 权限模式、审批与命令沙箱

底部权限菜单切换三种模式；切到**完全控制**需通过系统身份验证（Touch ID 或登录密码），失败保持原模式。

| 模式 | 能做什么 | 审批与边界 |
|---|---|---|
| 对话 `chat` | 只读浏览/搜索文件、读 PDF、记忆检索、任务面板、技能、提问、只读子代理 | 不能写文件、跑命令、联网、MCP |
| 安全 `sandbox`（默认） | 可读任意本地路径；**只能写工作区**；可跑受控 `run_command`；Git/工作台变更 | `run_command` 走 `.hive/policy.json` + Seatbelt，默认禁网；白名单自动允许，未知命令需审批，deny 直接拒绝；不支持管道/重定向/串联；不支持 shell/MCP/浏览器/Office |
| 完全控制 `full` | 写工作区外文件、`shell`、`http_get`/`web_search`、Office、MCP、受控浏览器、本机 Agent | 外部写入与外部执行**需审批**（10 分钟租约可按工具 + 目标复用，见下）；切换前需系统身份验证 |

**审批条**（输入区上方）显示工具名/主体与细节，按钮：**拒绝** / **允许 10 分钟** / **允许一次**。「允许 10 分钟」按「工具 + 目标」限定（命令、host、路径等），切换模式/会话或重启即失效；审批 5 分钟无响应按拒绝处理。读取不可信网页/搜索内容后，本轮后续联网强制重新审批（taint guard，不复用租约）；`browser_open` / `browser_interact` 每次调用都必须新鲜审批。审批与工具结果写入运行日志。

**工作区命令沙箱**：`.hive/policy.json` 可设 `allowCommands`、`denyCommands`（deny 优先）、`allowNetwork`（默认 false）、`defaultTimeoutSeconds`（60）、`maxTimeoutSeconds`（300）。命令按完整前缀匹配；策略文件非法时 fail-closed。Seatbelt 只允许写工作区、临时目录与构建缓存，拒绝读取 `~/.ssh`、钥匙串、HIVE 数据等敏感路径，不继承 API Key 环境变量；`swift test/build` 会自动加 `--disable-sandbox`（外层已沙箱）。策略文件来自工作区，恶意仓库可改白名单，但 deny 与 Seatbelt 边界不依赖白名单；使用前请审阅 `.hive/policy.json`。

**Git 与 PR**：只读 `status/diff/branches/review` 不审批；`branch/stage/commit/worktree` 需审批；`push`（非强制）与 `pr` 始终审批；**从不 force push、不自动提交/推送**。PR 用本机 `gh`，需先 `gh auth login` 并已推送 head 分支。工作台「变更」也提供创建/切换分支、暂存并提交、推送、创建 PR（对话框确认）。Git 命令由宿主进程执行，不是 Seatbelt 内。

### 5.4 文件变更、检查点与恢复

- **聊天内变更浮窗**：`write_file` 等返回文件变更后，输入区上方出现 `N 个文件 +X −Y` 徽章；悬停看行级 diff，点击固定/关闭。**每轮检查点**：run 开始前快照工作区文本文件、结束时 diff；独立于 Git，非 Git 工作区也能用。入口：侧栏 **运行日志** → 选运行 → **「文件 N」** 页签 → 查看 added/modified/deleted 与逐行 diff。
- **恢复**：可「恢复此文件」或「恢复整轮」。默认校验当前文件 hash：若本轮之后文件又被修改，会拒绝并列出冲突；确认框可选「强制恢复(覆盖之后修改)」。整轮恢复先全量预检，有冲突则一个文件都不写；快照被截断（超出数量/大小限制）时禁用整轮恢复。
- **覆盖范围与限制**：仅 UTF-8 文本文件，单文件 ≤1MB；最多 3000 文件 / 8M 字符 / 深度 12；跳过隐藏与构建/依赖目录、symlink、二进制、Office/图片；保留最近 100 轮（`checkpointRetentionLimit` 可改）。应用被强杀可能来不及 finalize；恢复只回退工作区文件，不改运行日志。它不是 Git 的替代品。
- **工作台**（侧栏「功能 → 工作台」）：文件（浏览/预览/在 Finder 显示）、变更（`git status --short` + diff、初始化 Git、分支/提交/推送/PR 面板）、Shell（**仅完全控制**可用，执行前有确认对话框，命令直接在本机执行，无沙箱隔离）。

### 5.5 运行日志、后台任务与子代理

- **运行日志**（侧栏「功能 → 运行日志」）：列出**当前会话、当前人格最近 100 条**运行；选中后可沿时间线回放（单步/播放；只展示，不重复执行副作用），查看 事件 / 问答 / 文件 页签；「复制 JSON」把该运行记录（含工具参数与结果，分享前脱敏）复制到剪贴板。事件覆盖模型、工具、审批、压缩、成本、Hook、诊断、提问等。完整文件导出用 `hive trace export`（第 13 节）。失败/取消/崩溃会保留用户消息与已产出的部分输出；启动时遗留 `running` 改为 `interrupted`；失败轮次的工具轨迹仍进入后续历史。重启/刷新后聊天只渲染有内容的 user/assistant 消息，工具循环的空占位与原始 tool 结果被折叠（完整轨迹在运行日志）。
- **后台任务**（侧栏「功能 → 后台任务」）：主 Agent 用 `run_subagent`（单个只读子代理）、`run_subagent_cluster`（2–4 个并行、只读隔离上下文）或 `spawn_background_task`（后台运行，立即返回）派生子任务。面板可查看状态/结果/产物、取消、手动重试、清理已结束任务；后台任务存本机 SQLite，App 重启后未完成项标「已中断」，**不自动续跑**，需手动重试。

### 5.6 产物预览

- Agent 交付文件后，消息下方出现产物卡片；点顶部 **预览** 可打开当前会话产物菜单，或「从本地选择文件…」临时预览任意本地文件。打开方式在 **设置 → 产物** 按类型配置：右侧边栏（默认）/ 独立窗口 / 系统默认应用；可一键「全部恢复右侧边栏」。
- 内置预览：HTML/网页用 WKWebView；PDF、Office、图片用 QuickLook；文本/代码用内置查看器。预览面板宽 430pt，可关闭。「预览」菜单只列**当前会话最近交付的产物**；历史版本、跨会话索引与「恢复为…」在「设置 → 开发者选项 → 产物台账」（第 9.4 节）。

### 5.7 搜索与命令入口

| 想找什么 | 入口 | 说明 |
|---|---|---|
| 帮助 | 设置 → 帮助 | 18 个主题索引 + 搜索框，按标题/摘要/分类/关键词/正文子串过滤，离线；见第 15 节 |
| 记忆 | 设置 → 记忆 | 顶部搜索框实时过滤待复核 / 已启用 / 已归档（按当前人格） |
| 技能/插件 | 侧栏「功能 → 插件市场」 | 搜索内置 / GitHub / 魔搭，或粘贴链接导入 |
| 仓库代码 | 让 Agent 调 `glob` / `grep` / `repo_map` / `symbol_search`，或「工作台 → 文件」 | 没有会话全文搜索、全局命令面板（⌘K）或自定义快捷键 |
| 快速提问 | 菜单栏六边形图标 | 输入后回车即发送到当前会话并打开主窗口 |

### 5.8 任务看板（预测任务面板，UX-1）

Agent 用 `todowrite` 预测接下来几轮的步骤；用户也可随时手动建/改。Beta 1 的任务看板**不在消息区常驻，也没有右上角浮层**；入口固定在 Header 右侧：

- **入口与进度**：checklist 图标按钮始终可用。没有未完成任务（或全部完成/取消且空闲）时显示「任务」；有未取消的 `pending` / `inProgress` 任务，或全部完成但本轮仍在运行时，显示 `已完成/总数`（如 `1/3`）并高亮。`done` 与分母都只统计**未取消**任务。点击打开 popover 看板（非独立窗口；点外部或按 Esc 关闭）。
- **看板卡片**：固定宽 336pt；只展示**未取消**任务，按「本轮 / 下一轮 / 后续」分组；1–2 个可见任务自适应高度，**>2 个内部滚动（最高 208pt）**；无任务时显示空状态提示，可直接添加（随时可预建计划）。它是 popover 而非常驻面板，无任务依赖、甘特图或拖拽排序（用上移/下移）。
- **添加**：卡片右上 `+` 或底部「添加任务」→ 填内容 + 预计轮次（本轮 / 下一轮 / 后续，或更多轮次，菜单可选 1–8）→「添加」/回车。添加后 Header 进度自动更新；Agent 的 `todowrite` 也能自动写计划。
- **行内与「更多」**：状态图标菜单改状态；优先级菜单；铅笔行内编辑（保存/取消）；`⋯` 菜单含 状态 / 优先级 / 预计轮次 / 上移 / 下移 / 删除任务。卡片头部 `⋯` 批量「全部完成 / 全部取消」，`+` 添加。`origin=user` 的条目带人物标记，Agent 不覆盖；revision 冲突时出现「保留我的 / 采用最新」，错误时点「刷新」。
- **自动滚动与归档**：成功结束一回合后 round 2→1、3→2；已完成/已取消项进入归档，卡片内「已归档 N」可展开查看；失败/取消的回合不滚动。已取消任务不再出现在看板、不计入进度分母（仍保留在存储中）。
- **与团队同步**：设置 → 团队 用当前计划中**未完成项**（最多 4 个）创建团队；团队任务状态实时回写同一份计划（`queued/failed/skippedBudget→pending`、`running→inProgress`、`completed→completed`、`cancelled→cancelled`），标题匹配的条目才改，用户其它条目保留。Header 进度、看板与团队面板读同一份计划。

<a id="cost"></a>
## 6. 成本与预算

### 6.1 设置 → 成本（常用）

面板包含：**启用成本记账与预算保护**开关；**预算 (USD)**（`0` = 不设上限但仍记账）；**周期**（每日 / 每月 / 累计）；**超限动作**（暂停 / 切换降级模型）与**降级模型 id**；当前周期摘要（已花 / 预算进度 / 运行数 / 已定价 / 未定价 / token）；按模型汇总；最近 15 条记录；账本路径。

- 默认**关闭**：关闭时不记账、不限制、不产生成本事件；开启后对所有走 `AgentLoop` 的运行生效：App 主对话、CLI/headless、`hive serve`、App 内网关、Automations、Eval rerun。账本在 `~/Library/Application Support/HiveHarness/costs/ledger.jsonl`，每次成功或预算暂停的运行追加一条记录；`hive run/serve --data-dir` 使用 `<data-dir>/costs/`。周期按本地时间：daily 当日 00:00 起、monthly 当月 1 日起、total 全量。
- 内置**示例**价格（USD / 百万 token，输入 / 输出 / 缓存输入）：`deepseek-chat` 0.27 / 1.10 / 0.07；`deepseek-reasoner` 0.55 / 2.19 / 0.14；`gpt-4o-mini` 0.15 / 0.60 / 0.075；`gpt-4o` 2.50 / 10.00 / 1.25；`claude-sonnet-4` 3.00 / 15.00 / 0.30；`claude-3-5-haiku` 0.80 / 4.00 / 0.08；`ollama`、`local-fallback` 为 0。**价格只是估算、可能过期**，以供应商账单为准。
- **未定价模型**：不在表里的模型按 `$0` 记录并标 `priced=false`（界面显示「未定价」，`--max-unpriced` 可拦住）。Beta 1 内置表**没有** `deepseek-flash` / `deepseek-v4-pro` 等新模型；使用它们请在 `config.json` 的 `cost.prices` 补价（6.3），否则预算保护不会按真实成本生效。价格按模型 id 子串匹配、最长匹配优先。

### 6.2 预算门禁与 COST-2 自动降级

1. **运行前**：读取当前周期已花；`已花 ≥ 预算` 则拒绝新运行（不调用模型、不产生费用；App 报错，CLI 退出码 1）。
2. **运行中**：每轮模型调用后累计本轮成本；若 `本轮成本 ≥ 剩余预算` 且本轮还请求了工具：
   - **暂停（默认）**：不执行本轮待执行工具（避免未验证副作用），返回 `engine=budget-paused` 的说明；已发生的模型费用仍记账；下一次新运行会被预检拒绝。
   - **切换降级模型（COST-2）**：`cost.on_budget_exceeded="switch"` 且配置了可解析、已启用的 `fallback_model_id` 时，记录「成本降级切换」事件，**保留并执行本轮已请求的工具**，下一轮改用 fallback 模型继续本次运行；之后不再因原预算反复暂停。找不到 fallback、或当前已是 fallback 时回退为暂停。
3. 本轮最后一次调用若是直接最终回复（无工具调用），费用可能略超预算；下一次运行会被前置门禁拦住。**失败运行不计费**（真实已消耗 token 可能未入账，属保守缺口）。

**COST-2 限制**：只切一次、无多级 fallback、不自动切回主模型、无按任务智能路由；降级后本次运行可能超原预算（实际记账，后续新运行仍被拦截）；fallback 需在默认 Agent 回退链或配置模型中可解析且启用（本地 Ollama 也可）；上下文管理仍按初始主模型窗口构造，fallback 窗口更小时可能估算偏大；账本按一次运行一条记录、归到主模型（byModel 不精确分模型，但总成本正确），事件保留 from/to。**团队**每个 agent 有独立 DB/账本，团队面板只显示按价格表估算的 `spentUSD`，不进入设置→成本的默认报表。

### 6.3 自定义价格与 CLI 报表/门禁

设置界面不编辑价格表。退出 App 后编辑 `~/Library/Application Support/HiveHarness/config.json` 的 `cost.prices`（按模型 id 子串匹配），再启动 App：

```json
"cost": {
  "enabled": true, "budget_usd": 5, "period": "daily",
  "prices": {
    "deepseek-flash": { "input_per_million": 0.00, "output_per_million": 0.00, "cached_input_per_million": 0.00 }
  }
}
```

> 上面 `0.00` 只是占位，请按你的供应商当前单价填写。修改后重启 App 生效；CLI 每次启动重新读配置。

```bash
hive cost report [--period daily|monthly|total] [--data-dir PATH] [--json]
hive cost gate --period daily --max-spent-usd 5 --max-single-run-usd 1 --max-unpriced 0 [--json]
```

`cost gate` 任一指定阈值不通过即 exit 1（参数错误 2）；阈值全部可选、至少给一个；等于阈值算通过。**门禁只读取已启用 `cost.enabled` 时写入的账本**：若从未开启保护，账本为空、门禁会通过但没有保护意义；未定价模型按 $0，可用 `--max-unpriced 0` 强制暴露。详见 [COST_GOVERNOR.md](COST_GOVERNOR.md)、[OBSERVABILITY.md](OBSERVABILITY.md)。

<a id="team"></a>
## 7. 团队：worktree 并行 Agent

**是什么**：把当前任务计划拆成最多 4 个并行子任务，每个任务有自己的 Git worktree + 分支（`hive/<teamSuffix>/agent-N`，位于 `.hive/worktrees/...`）、独立 sandbox Agent 与独立数据库（`team-runs/<task-id>/`）；完成后各自自动提交（`team: <标题>`），**不自动合并/推送**。团队面板每 250ms 刷新磁盘状态。

### 7.1 前置条件

- **当前工作区必须是 Git 仓库**。App 工作区固定为 `~/Documents/HiveHarness`；如果这里还不是仓库，先在终端 `cd ~/Documents/HiveHarness && git init && git add -A && git commit -m "init workspace"`（先配好 git 的 `user.name` / `user.email`）。也可用 CLI 的 `--workspace` 指向任意 Git 仓库。
- 当前会话**不忙**、当前没有运行中的团队；当前会话「任务看板」里至少有一个**未完成**任务（`pending` / `inProgress`；团队取前 4 个，不自动新建计划条目）。不满足时「创建团队并运行」按钮禁用。
- 合并前需切回 base 分支且**已跟踪改动干净**（未跟踪文件不阻止，如 `.hive/worktrees`）；base 分支是创建团队时的当前分支。

### 7.2 创建与运行（设置 → 团队）

1. 先在对话里让 Agent 用 `todowrite` 生成任务计划，或用头部「任务」手动添加；确保要做的事是「未完成」状态。
2. 打开 **设置 → 团队**。面板会列出「N 个未完成任务（取前 4 个）」。
3. 填**团队目标**（可选；默认当前会话最近一条用户消息的前 500 字）、选**并发**（2 / 3 / 4；上限夹取到 2–4）、可选**软预算 USD**，点「创建团队并运行」。
4. 每个 agent 以 **sandbox** 模式在各自 worktree 中运行：无审批回调，需要审批的工具一律拒绝；`run_command` 仍走 `.hive/policy.json` + Seatbelt；提示词要求只改自己的 worktree，不切换/合并/推送。
5. 任务成功后自动 `git add` + `git commit`（无改动则记录当前 HEAD；git 身份未配置时提交失败只记录，`commitHash` 可能为空）。
6. 任务状态由团队面板回写 TaskPlan（见 5.8）；**用户自己改的未匹配条目不会被覆盖**。

### 7.3 暂停、恢复、取消、审查与合并

| 操作 | 行为 |
|---|---|
| 暂停 | 只阻止**新任务**启动；正在运行的任务会让它完成；状态变 `paused` |
| 恢复 | 继续启动排队中的任务；仅对**本 App 进程内启动且仍在运行**的团队有效 |
| 取消 | 排队任务直接取消；运行中的任务尽力取消（`cancelled`） |
| 审查 | 只读：每个已完成任务显示 ahead commits 数、改动文件数、`git merge-tree` 冲突文件预检；不改工作区/分支 |
| 合并 | 仅对已完成任务出现「合并」菜单：**默认（冲突则中止）** / **分支优先（覆盖冲突）** / **base 优先（覆盖冲突）**；合并结果与冲突文件写入团队提示消息 |

- 合并策略：默认先用 `merge-tree` 预检，有冲突则返回 `conflict` 且不动工作区；合并中冲突会 `git merge --abort` 恢复 base 工作区。`prefer-branch` 等价 `-X theirs`，`prefer-base` 等价 `-X ours`，均为显式覆盖策略，非自动。
- **不会自动合并、push、PR、跑测试/CI**；合并后需自行验证并提交/推送。
- 每个 agent 独立 DB，团队跨 agent 不共享会话与长期记忆；团队总成本仅为价格表估算的 `spentUSD`（按任务估算），不并入 App 成本报表；软预算只在**启动新任务前**检查，运行中的并发任务可能超出。

### 7.4 已知限制与清理

- **App 重启后运行中的团队不会自动恢复**；worktree、分支与 `teams/<team-id>.json` 保留，需重新创建或手工处理；CLI/历史团队可在面板查看/审查，但暂停/恢复/取消仅对本进程启动的活动团队有效。
- **worktree/分支不自动清理**。审查/合并后若不再需要，按任务记录里的 `worktreePath` / `branch` 手工清理：`git worktree remove <worktreePath>`，再 `git branch -d <branch>`（确认已合并再删）。`.hive/worktrees/` 属未跟踪目录，不阻止合并。
- 创建后团队目标、并发、预算不可在 UI 修改；独立 worktree 都从同一 base 创建，后合并的分支之间可能冲突，需按序审查合并或手工解决；冲突解决仅有 abort / prefer / 手工，无自动三方合并；合并后无自动测试/CI 门禁。
- 团队使用 `.hive/policy.json` 的 sandbox 权限；外部写入、Shell、联网、浏览器、MCP 等 full-only 能力在团队里不可用。

<a id="settings"></a>
## 8. 设置项速查

打开方式：侧栏底部头像/用户名，或 `⌘,`；设置窗口 940×700，打开默认落在「外观」（不会一进入就读取全部钥匙串 Key）。Beta 1 的侧栏分为 **常用**（12 项，含「工具」「本地账号」）与 **开发者选项**（7 项，**默认折叠**；点击标题展开，标题下注「高级能力，默认收起 · 点击展开」）；分组只影响展示顺序，19 个页面全部保留；侧栏在 700pt 高度下可纵向滚动。

| 分组 | 页面 | 做什么 / 关键点 |
|---|---|---|
| 常用 | **外观** | 主题（跟随系统/浅色/深色）、液态玻璃强度 0–100%（默认 55%）、侧栏宽度 200–360pt、显示底部 Token 用量栏、实时玻璃预览、「恢复默认外观」 |
| 常用 | **模型** | 本机 Ollama 扫描/一键接入；Provider（端点类型、Base URL、启用、API Key→钥匙串、API 协议）；模型（展示名/模型 ID/提供商/启用/自动上下文/窗口/输出/工具/视觉/仅辅助）；Agent 回退链；右上「保存」 |
| 常用 | **Agent** | 默认人格、最大工具轮数 1–40（默认 12）、成功后自动提炼技能提案、写 Swift 后自动诊断（SourceKit-LSP，默认开）、主动提问（关闭/平衡/积极）；Hooks 全局开关（默认关）；受控浏览器开关（默认关）；工作区与数据库路径；「保存」 |
| 常用 | **人格** | 7 个内置人格（assistant / engineer / researcher / writer / analyst / planner / tutor）+ 自定义；内置可编辑为覆盖、可恢复默认、不可删；自定义可增删改；保存在 `~/Documents/HiveHarness/personas/<id>.json` |
| 常用 | **成本** | 成本记账/预算保护开关、预算 USD、周期（每日/每月/累计）、超限动作（暂停/切换降级模型）与降级模型 id、周期报表、按模型汇总、最近记录、账本路径 |
| 常用 | **团队** | 用当前未完成任务创建 worktree 团队（最多 4）；并发 2–4、软预算；暂停/恢复/取消；审查/合并菜单；团队列表与提示。见第 7 节 |
| 常用 | **产物** | 按产物类型（HTML / PDF / Office / 图片 / 文本 / 代码 / 其它）设置打开方式：右侧边栏 / 独立窗口 / 系统默认应用；「全部恢复右侧边栏」 |
| 常用 | **记忆** | 待复核收件箱（采纳/忽略）、已启用、已归档；顶部搜索；手动添加/编辑/删除；置信度与来源；按当前人格隔离。自动捕获先入待复核，采纳后才进入检索/上下文；30 天未复核自动归档 |
| 常用 | **帮助** | 内置搜索式帮助（18 个主题，离线），见第 15 节 |
| 常用 | **关于** | 产品名、版本（`Beta 0.1.0`，构建号 `0.1.0-beta.1`，以 Release 与关于页为准）、核心版本与 Beta 提示 |
| 开发者选项 | **规则** | 项目规则（`HIVE.md` / `AGENTS.md` / `CLAUDE.md` / `.hive/rules`）查看、来源/范围/优先级/内容预览、重新扫描、启用开关（默认开）。只读、不执行 |
| 开发者选项 | **自动化** | 本地 Automations 全局开关（默认关）、重新扫描、列表/上次运行/立即运行；配置编辑在 `.hive/automations.json`（页面不提供在线编辑器）。见 9.3 |
| 开发者选项 | **产物台账** | 独立产物索引：版本、SHA-256、来源 run/tool、保留期、blob 快照；刷新、清理过期、在 Finder 显示、恢复为…。见 9.4 |
| 开发者选项 | **供应链** | 技能/插件权限清单、哈希、Ed25519 签名信任、篡改检测审计；隔离/恢复；隔离区列表。见 9.5 |
| 开发者选项 | **MCP** | 直接编辑 `mcp/servers.json`（stdio: command/args；http: url/headers；`enabled`），「保存并重载」/「重新载入」；MCP 工具仅完全控制模式 + 每次审批 |
| 开发者选项 | **技能** | 启用开关、重新载入、打开技能目录、归档 30 天未用技能；待审技能提案（查看/批准/拒绝）；版本历史（备份/回滚）；检查更新；内置/市场来源 |
| 常用 | **工具** | 6 个本地实用工具（calc/json_query/datetime/hash_text/diff_text/regex）总开关与逐项开关；可选在线增强 Jina Reader/Tavily（默认关闭）；Key 按 provider 存 Keychain |
| 开发者选项（默认折叠） | **网关** | 本地 OpenAI 兼容网关：端口（默认 8788）、Bearer Token（仅钥匙串、必填）、默认人格、启动/停止、保存配置、接入 Base URL 复制与示例。仅监听 127.0.0.1，只读工具集与独立会话 |

<a id="advanced"></a>
## 9. 进阶与开发者功能

> 多数能力位于「设置 → 开发者选项」，或由工作区文件 / CLI 驱动。启用前请读完边界与默认关闭策略；单项完整说明见对应 `docs/*.md`；`hive` CLI / `hive serve` / `HiveHarnessEval` 命令见第 13 节。

### 9.1 项目规则（设置 → 规则）

- 自动加载工作区 `HIVE.md`、`AGENTS.md`、`CLAUDE.md` 与 `.hive/rules/**/*.md`，**只读、不执行**；同目录 `.hive/rules/*.md` 优先级最高，目录越深越覆盖根规则（子目录规则只影响该范围；Beta 1 仍全部加载）。默认开启（`projectRulesEnabled`）。预算：单文件 12k 字符、最多 24 条、总 32k 字符，超限保留高优先级；跳过 `.git`/`.build`/`node_modules` 等与工作区外 symlink。设置页可查看来源/范围/深度/优先级/内容、重新扫描、启用/关闭；Context Bill 有「项目规则」分项。
- 规则会进入模型上下文，等同于项目代码；不执行其中命令，也不能覆盖系统安全约束。限制：无 `@import`、无静态冲突合并/校验。详见 [PROJECT_RULES.md](PROJECT_RULES.md)。

### 9.2 本地 Hooks（设置 → Agent 开关 + `.hive/hooks.json`）

- **双重默认关闭**：全局「设置 → Agent → 启用工作区 Hooks」+ 工作区 `.hive/hooks.json` 的 `"enabled": true`；两者同时为真才加载，工作区文件不能自行打开全局开关。事件：`run.start` / `run.finish` / `run.error` / `tool.after` / `file.write` / `git.commit`；`matcher` 可为工具名、工作区相对路径 glob 或当前分支名（省略 / `*` = 全部）。每事件按配置顺序执行一次；hook 不递归触发 `tool.after`。
- `command` 为单个简单命令（≤2000，无管道/重定向/变量插值），交给 `run_command`：走 `.hive/policy.json` + Seatbelt（默认禁网）；白名单自动执行，未知命令审批，deny 直接拒绝；审批与每次执行写运行日志（`approval` / `hook` 事件）；输出**不进入模型上下文**。配置非法 fail-closed；同步执行可能拉长本轮时间。示例：[hooks.example.json](hooks.example.json)、[HOOKS.md](HOOKS.md)。

### 9.3 本地 Automations（设置 → 自动化 + `.hive/automations.json`）

- **双重默认关闭**：设置 → 自动化全局开关 + 工作区 `.hive/automations.json` 的 `"enabled": true`。最多 16 条；字段 `id / name / trigger / cron|path|event / prompt / persona / enabled`。触发：`schedule`（5 段 cron，本地时区，支持 `*`/列表/范围/步进，不支持名称/宏；日与周同时限制按 AND）；`file`（工作区相对 glob，首轮建基线，之后变化才触发；`*` 不跨 `/`，`**` 任意层）；`gitHook` 仅 `post-commit`（监听 HEAD 变化，不改 `.git/hooks`，首轮建基线）。
- **仅 App 运行期间**每 15 秒 tick；错过不补跑；同一时刻只运行一个；**固定只读**（chat 模式 + 只读工具白名单、独立 thread `automation_<id>`、不能写/跑命令/改 Git、审批一律拒绝、不递归 hooks、不触发技能自进化）。
- 结果：正常 `RunRecord`、`automations/state-<workspaceHash>.json` 的 `lastRuns`、`automations/audit.jsonl`；设置页可看上次结果并「立即运行」。无在线编辑器/无后台 daemon/launchd；cron 复杂调度请拆规则或写明确表达式。详见 [AUTOMATIONS.md](AUTOMATIONS.md)。

### 9.4 产物台账（设置 → 产物台账）

- 独立于会话/工作区的产物索引：`~/Library/Application Support/HiveHarness/artifacts/index.jsonl` 元数据 + `blobs/<sha256>` 内容快照；记录 path/kind/size/sha256/run/thread/tool/version/expiresAt；同 path 版本递增，默认保留 30 天；`prune` 清过期记录与无引用 blob。Agent 成功运行后从工具 `files/changes` 自动记录（App 主对话、CLI/headless、serve、网关、Automations 都接入）；清空会话、覆盖文件不会丢索引，可「恢复为…」/在 Finder 显示。限制：纯 shell 写出的文件、目录、>50MB 不自动记录；无加密；保留期不可在 UI 配。详见 [ARTIFACTS_HANDOFF.md](ARTIFACTS_HANDOFF.md)。

### 9.5 供应链安全（设置 → 供应链）

- 审计用户技能与插件工坊目录：每个目录可有 `.hive-supplychain.json`（逐文件 SHA-256、contentHash、权限清单、risk、可选 Ed25519 签名）；状态 `valid`（哈希匹配 + 签名有效 + key 受信任）/ `unsigned` / `unstamped` / `tampered` / `untrusted` 与 `high-risk` 计数。签名私钥在钥匙串 `supplychain.signing_key`；信任库 `supplychain/trusted_keys.json`；`stamp --sign` 默认本地信任该 key，第三方公钥用 `trust` 显式信任。页面可查看权限 notes / 问题、隔离（移入 `supplychain/quarantine/items/` 可恢复）、恢复、隔离区列表；技能版本回滚在「技能」页。
- **安装/更新不会自动盖章**；无 PKI/吊销/在线校验；本地 TOFU 信任；权限清单是声明式展示而非运行沙箱；审计手动触发、无后台监控；隔离只移目录不删除。HIVE 只执行声明式 SKILL/MCP，不执行插件 TS/handler/hooks/commands。详见 [SUPPLY_CHAIN.md](SUPPLY_CHAIN.md)。

### 9.6 MCP、技能与插件市场

- **MCP**（设置 → MCP）：编辑 `~/Documents/HiveHarness/mcp/servers.json`。`{"servers":[{"id","name","type":"stdio|http","command","args","url","headers","enabled"}]}`，也兼容 Claude/VS Code 的 `{"mcpServers":{...}}` 与单服务器 `*.json`；保存并重载后生效。工具名为 `mcp__<server>__<tool>`，**仅完全控制模式可用，每次调用前审批**；网关、Automations、团队不暴露。stdio 服务器会作为本机进程以你的权限运行，`headers` 明文存于 `servers.json`（勿提交），只安装可信服务器；`enabled` 为 false 或配置错误时工具不出现，检查运行日志。
- **技能**（设置 → 技能）：用户技能在 `~/Documents/HiveHarness/skills/<id>/SKILL.md`；可启用/停用、重新载入、查看版本并回滚、检查市场更新。`autoEvolveSkills` 默认开：约每 10 次工具迭代触发反思，优先 patch 现有技能，提案进 `_proposals` 必须人工批准才启用；风险扫描、正文 24k / 描述 60 字上限；使用计数 30 天归档；操作记 `_ledger.jsonl`；历史在 `_versions/<id>/<timestamp>/`。Agent 用 `list_skills` / `run_skill` 调用。
- **插件市场 / 插件工坊**（侧栏「功能 → 插件市场」）：内置卡片、GitHub、魔搭；支持链接导入与批量安装、来源/校验/更新；插件工坊生成声明式 `plugin.json` + `SKILL.md` + 可选 MCP。安装只写 `SKILL.md` 与 MCP 配置（**MCP 默认停用**，需在 MCP 页启用）；`commands`/`hooks` 仅兼容展示、不执行；DSH Cordis/TS 代码插件不执行。GitHub Token 存钥匙串（未认证 60 次/时，认证 5000 次/时）。

### 9.7 本地网关（设置 → 网关）

- 仅监听 `127.0.0.1`（默认端口 8788）；**必须设置 Bearer Token**（空 Token 拒绝启动；Token 存钥匙串 `gateway.bearer_token`，旧 `config.gateway.token` 仅作迁移来源）；`config.gateway.enabled=true` 时 App 启动自动拉起，可在设置页启动/停止并复制 Base URL。
- OpenAI 兼容：`GET /v1/models`、`POST /v1/chat/completions`（`stream=true` 走 SSE）；客户端填 `http://127.0.0.1:8788/v1` 与 `Authorization: Bearer <token>`。使用独立 `gateway_` 会话前缀，**固定 chat 模式 + 只读工具白名单**（`read_file` / `list_dir` / `glob` / `grep` / `read_pdf` / `search_memory` / `list_skills` / `run_skill` / `repo_map` / `symbol_search`），不继承写文件、记忆写入、任务面板、子代理、MCP、`ask_user`；与 `hive serve`（自有 JSON/NDJSON 桥）是两个入口。

### 9.8 受控浏览器（N8a/N8b，默认关闭）

- 三个条件同时满足才可用：设置 → Agent 开启「启用受控浏览器」；工作区 `.hive/browser.json` 设 `"enabled": true` 与 `allowed_domains`；当前为**完全控制**模式。需本机 Chrome；`browser_open` / `browser_interact` 每次调用都强制新鲜审批（不复用租约）。只访问 allowlist 内公网 http(s)：精确域或 `*.example.com`（不匹配裸域），最多 50 个，不支持 `*` / URL / IP / 端口；`Fetch` 拦截所有请求，localhost、私网、IP 直连、非白名单一律阻断；初始 host 做 DNS pin；每次独立临时 profile、禁止下载、只返回标题/可见文本/最终 URL/PNG 截图（`~/Library/Application Support/HiveHarness/browser/artifacts/<uuid>/screenshot.png`）与拦截摘要，不返回原始 HTML/cookie。
- `browser_interact` 单次调用内最多 12 步：`click` / `type` / `press` / `wait` / `scroll`，不执行任意 JS；不支持 iframe / contenteditable / 文件上传 / 拖拽；无跨调用持久会话/cookie/登录态；读到的内容会触发后续联网 taint 重审。审批与结果隐藏输入文本，但**运行台账的 tool trace 仍记原始参数**，勿输入真实密码/密钥。Chrome 不在 Seatbelt 内；无视觉理解/无障碍树；无 Mac CUA。详见 [BROWSER.md](BROWSER.md)。

### 9.9 诊断、仓库地图、Eval 与 trace

- **自动诊断**（设置 → Agent，默认开）：工具写入/修改 `.swift` 后（最多 4 个文件）调用 `/usr/bin/sourcekit-lsp`，把错误/警告以 `[自动诊断]` 回填下一轮并写 `diagnostic` 事件；也可用只读 `diagnostics` 工具（chat/sandbox/full 可用，gateway 不暴露）。仅 Swift；每次调用新起 LSP 进程（总超时 20s）；服务缺失/不可用静默跳过；手动编辑不触发；无 clangd / tsc / pyright、无 quick fix。**仓库地图**：只读 `repo_map` / `symbol_search` + 动态上下文 `[仓库地图]`（4000 字符 / 60 符号，Context Bill 有分项）；启发式正则、非 AST；最多 3000 文件、仅工作区；进程内缓存不落盘。详见 [DIAGNOSTICS.md](DIAGNOSTICS.md)、[REPO_INDEX.md](REPO_INDEX.md)。
- **Eval 2.0**：`scripts/eval.sh`（`capture` / `run` / `rerun` / `capture-failure` / `report`）。rerun 真实重跑、`--trials k` 算 pass@k / pass^k、`--models A,B` A/B、`--judge-model` + case 的 `judgeRubric` / `judgeMinScore`（fail-closed）、`--gate-pass-rate` / `--gate-pass-power-k` 退出码门禁；报告在 `evals/suite-report.json`。rerun 需 `--workspace`（建议临时/专用目录），默认 sandbox、非交互拒绝审批，受成本 Governor 约束；真实调用花你的模型预算；无并行 trial / 断点续跑 / 编辑 UI。详见 [EVAL_V2.md](EVAL_V2.md)。
- **trace 导出**：`hive trace export --run <id>`（或 `--thread` + `--persona`）生成 OTLP JSON（默认）或 JSONL：根 span `hive.run` + `gen_ai.chat` / `hive.tool` / `hive.approval` / `hive.diagnostic` / `hive.cost` 等子 span，字符串属性启发式脱敏、detail 截断；**不联网发送**、不导出完整 prompt/工具参数；无 collector 推送、无 UI viewer。`hive cost report|gate` 见 6.3，`hive serve` 见 13.1。详见 [OBSERVABILITY.md](OBSERVABILITY.md)。

### 9.10 隔离测试环境（QA）

开发、测试、截图时可用环境变量启动 App，避免接触正式数据与真实 Key（普通用户不需要）：

- `HIVE_DATA_DIR` 覆盖 App 数据根目录（默认 `~/Library/Application Support/HiveHarness`；DB、config、成本/检查点/产物/团队等）；`HIVE_WORKSPACE` 覆盖 App 工作区（默认 `~/Documents/HiveHarness`）；`HIVE_KEYCHAIN_SERVICE` 覆盖钥匙串 service（默认 `com.hiveharness.app`；测试用独立 service，不碰真实 Key）。
- 在启动 App 的终端环境中设置（如 `HIVE_DATA_DIR=/tmp/hive-qa HIVE_WORKSPACE=/tmp/hive-qa-ws HIVE_KEYCHAIN_SERVICE=com.hiveharness.qa .build/debug/HiveHarness`）；CLI 对应 `--data-dir` / `--keychain-service`。仅用于 QA/隔离，**不要**带着这些变量操作正式数据；正式使用请恢复默认。

### 9.11 工具与在线增强（Beta 新增）

设置 → 常用 → **工具**：

- **本地实用工具（默认开启）**：`calc`（安全算术，不执行代码）、`json_query`（内联/文件 JSON 路径）、`datetime`（时区/格式）、`hash_text`（SHA-256/SHA-1/MD5）、`diff_text`（unified diff）、`regex`（匹配/替换）。总开关 + 单项开关；关闭后不注册；按用户问题相关性按需暴露（ToolSelector），无关对话不增加上下文工具。
- **可选在线增强（默认关闭）**：
  - Jina Reader（默认 provider）：`web_extract`，目标 URL 发给 r.jina.ai；可免 Key。
  - Tavily：`web_extract` + `online_search`；需自己的 Key；查询/URL 发给 api.tavily.com。
  - Key 按 provider 分槽存 Keychain（`tools.jina.api_key` / `tools.tavily.api_key`），不写入 config/本地账号/日志；仅用官方固定 HTTPS 端点（自定义 endpoint 忽略）；本地/私网 URL 拒绝。
  - 与 `web_search` 同为外部执行：仅「完全控制」模式可用 + 审批；返回内容纳入 taint，后续联网重新审批。
  - 失败会明确报错，不自动切换第二家第三方；Jina 在部分网络可能超时（QA 环境实测超时）；Tavily 需 Key（未用真实 Key 实测，协议由 mock 覆盖）。
- 调研与后续（SearXNG、csv_query、按在线工具单项开关、自动回退、OAuth 远程 MCP 等）：`docs/TOOLS_RESEARCH.md`。

<a id="privacy"></a>
## 10. 隐私与安全

**留在本机**：工作区文件、SQLite `agent.db`（会话/任务计划/记忆/运行日志/用量）、`config.json`、检查点、产物台账 blob、团队状态、技能/人格/MCP 配置、Eval 数据、运行 trace 导出文件（由你保管）。API Key / Token / 签名私钥在 macOS 钥匙串，service `com.hiveharness.app`（首次解锁后可读、仅本机、不做 iCloud 同步）。

**会离开本机的内容**：

- 调用云端模型时：当前请求的消息、工具结果与必要上下文（项目规则、记忆、技能索引、任务计划、仓库地图、压缩摘要等）会发给该 Provider；Provider 的数据保留由它自己决定。
- 你批准的工具：`http_get` / `web_search`（请求 URL/查询与数据）、`browser_*`（访问的 URL 与页面交互）、MCP 服务器（传给外部服务的工具参数）、`office_*`（本机 Office 自动化）、Git push/PR（推送代码到远端）等。
- 本地 Ollama 不把对话发给云；但工具联网仍受审批与模式限制。
- 失败运行、被拒绝的工具仍可能已在本地留下日志；不要把密钥写进提示词/工具参数/网页表单。

**默认关闭 / 默认开启**：成本保护、Hooks、Automations、受控浏览器、网关默认**关闭**；项目规则、自动诊断、技能提案默认开启；MCP 需手动配置并启用（从插件市场安装的 MCP 默认停用）。切到完全控制需系统身份验证。工作区文件（`.hive/*.json`、规则、技能）来自项目/外部，等同代码对待；恶意仓库可影响模型行为，但不能绕过系统安全约束、审批与 Seatbelt。

| 边界 | 已实现 | 未做 / 限制 |
|---|---|---|
| 文件与命令 | 三模式；工作区外写/外部执行审批；`run_command` Seatbelt + 策略；默认禁网；`swift` 自动 `--disable-sandbox`；敏感路径拒读；不继承 API Key | 完全控制 `shell` 在宿主机直接执行（需审批，无沙箱）；管道/重定向需 shell；Seatbelt 仅 macOS；临时/缓存目录可写是构建妥协 |
| 网络与审批 | `http_get` 仅公网 http(s)，DNS pin + 逐跳校验、禁代理、拒 userinfo、响应截断；读网页后联网强制重审；网关/Headless 只读或 token；10 分钟租约按工具+目标，切模式/会话/重启失效；taint/浏览器强制新鲜审批；审批与工具调用全程台账 | 不是内容级 DLP；不判断请求是否真的带出网页内容；企业代理环境不支持；重定向到公网其他 host 允许；浏览器仅初始 host pin；无逐次 2FA；审批等待 5 分钟自动拒绝；完全控制 shell 一旦允许即宿主机权限 |
| 密钥与脱敏 | Key/Token/签名私钥进钥匙串；Secret 扫描脚本 + CI 全历史扫描；Capsule/trace 导出启发式脱敏（Bearer、`sk-`、`ghp_`、`github_pat_`、api_key/secret/password 等 → `[REDACTED]`）并截断 | 脱敏是启发式；`--json`/`--jsonl` 工具 trace、运行日志、`browser_interact` 原始参数可能含敏感输入；MCP `servers.json` 的 headers 明文；`config.json`、`.hive/*.json` 可能含内部路径/域名 |
| 供应链 | `.hive-supplychain.json` 哈希/权限/风险清单；Ed25519 + 本地信任库；篡改/未签名/未信任/未盖章审计；隔离/恢复；不执行插件 TS/handler/hooks/commands | 安装不自动盖章；无 PKI/吊销/在线验证；TOFU 信任；权限是声明式展示，不是运行沙箱；审计手动；隔离不删除 |
| 浏览器与外部工具 | allowlist + 逐动作审批 + CDP Fetch 全拦截 + 隔离 profile + 禁下载 + 截图/文本最小输出；Office 走本机 Microsoft Office + 自动化权限；MCP 每次调用审批；Git push/PR 审批；团队/Headless 无审批即拒绝外部动作；网关只读白名单 | Chrome 不在 Seatbelt 内（依赖 Chrome 自身 sandbox）；无跨调用持久会话；输入文本进运行台账；MCP 服务器、完全控制 shell 以你的用户权限运行；没有 OS 级隔离；没有屏幕录制/辅助功能自动化实现（也不会请求这些权限）；Mac CUA 未实现 |

**清理本地数据**：退出 App 后，删除 `~/Library/Application Support/HiveHarness/` 与 `~/Documents/HiveHarness/`（工作区文件、上传、技能、插件工坊等项目一并删除）；钥匙串条目需在「钥匙串访问」中搜索 `com.hiveharness.app` 手动删除；本地签名身份同样在「钥匙串访问」删除。只删数据库会保留工作区文件，反之亦然。**操作前先备份（第 11 节）；删除不可恢复。** 只清理某一类：删 `costs/ledger.jsonl` 会重置预算累计（建议先停用/调整预算）；会话在 App 内删除（会一并清理运行记录）；产物台账在设置页「清理过期」。**不要**在 App 运行时直接删/改 `agent.db` 与 `config.json`。

> Beta 1 的安全边界是工程实现与测试覆盖的边界，**未经第三方安全审计**；没有本地静态加密（依赖 FileVault 与系统账户）、没有云备份、没有多用户权限模型。重要/敏感数据请先用小范围、专用工作区、低成本模型验证。

<a id="backup"></a>
## 11. 备份、恢复、卸载与升级

### 11.1 备份（Beta 1 手动）

没有内置备份/恢复按钮。**退出 App（⌘Q，并退出菜单栏图标）后**复制两处目录即可（含数据库、配置、检查点、账本、产物 blob、团队状态与工作区文件）：

```bash
# 退出 App 后执行；仅创建备份副本，不修改原数据
mkdir -p "$HOME/Desktop/hive-backup"
ditto "$HOME/Library/Application Support/HiveHarness" "$HOME/Desktop/hive-backup/ApplicationSupport-HiveHarness"
ditto "$HOME/Documents/HiveHarness" "$HOME/Desktop/hive-backup/Documents-HiveHarness"
```

- 备份**不包含钥匙串**：API Key、网关 Token、GitHub Token、供应链签名私钥需另行安全保存，或恢复后重新填写。换到另一台 Mac 必须重新填 Key。
- `agent.db` 使用 SQLite WAL；运行中复制可能拿到不一致快照，务必先退出 App；重要操作（升级、换签名、批量清理）前单独备份。
- 仓库开发者：`./scripts/export_bundle.sh` 生成 `build/HiveHarness.bundle` 可离线迁移完整 Git 历史（与用户数据无关）。

### 11.2 恢复

1. 退出 App；把当前两个数据目录**改名留底**（不要直接删）。
2. 把备份的两个目录复制回原路径（目录名必须是 `HiveHarness`）。
3. 重新打开 App；同一台 Mac、同一签名身份下钥匙串条目通常仍可读，若系统重新询问授权点允许即可。换机器/换签名后，在「设置 → 模型」重填 API Key，在网关/插件市场/供应链页重填 Token；密钥类数据无法从文件恢复。
4. 只恢复部分内容：单独恢复 `config.json`（配置）、`agent.db`（会话/记忆/运行日志）、`~/Documents/HiveHarness`（工作区/技能/人格）均可行；**不要跨版本用新配置覆盖旧版**，并注意旧备份可能引用已不存在的模型/技能。恢复后检查：设置 → 模型回退链、成本预算、团队面板；密钥缺失时先重填 Key。

### 11.3 升级

- Beta 1 **无 App 内自动更新**。升级：从 Release 下载新包替换 `/Applications/HiveHarness.app`（或 `git pull` 后 `./scripts/make_app.sh`）。数据在 App 包外，替换 App 不会删除数据；升级前仍建议按 11.1 备份。首次启动会归一旧配置（补默认值、旧 `maxRounds=6` 迁为 12、旧单模型配置转 Provider/Model/Group）；若两个安装签名身份不同，系统可能要求重新授权文档目录/钥匙串一次，数据不变。稳定签名可避免频繁授权。
- 从旧 `ShizukuClaw` 迁移：仅当新目录不存在时复制旧数据目录；旧钥匙串 Key 不会自动迁移，需重填。

### 11.4 卸载

1. 退出 App 与菜单栏图标；删除 `/Applications/HiveHarness.app`（或仓库内 `build/HiveHarness.app`）；按需删除 `~/Library/Application Support/HiveHarness/` 与 `~/Documents/HiveHarness/`（注意工作区里有你的文件/上传/技能，确认再删）。
2. 在「钥匙串访问」搜索并删除 service 为 `com.hiveharness.app` 的条目（API Key、网关 Token、GitHub Token、`supplychain.signing_key` 等）；如装过本地签名，删除 `HIVE's Harness Local Signing` 证书/身份（`~/Library/Application Support/HiveHarness/signing/` 随数据目录一起删）。
3. 如运行过 `scripts/install_git_hooks.sh`，在对应仓库删除 `.git/hooks/pre-commit` 与 `.git/hooks/pre-push`（仅该仓库的 secret 扫描钩子）。

<a id="faq"></a>
## 12. 常见问题与故障排查

| 症状 / 问题 | 原因与处理 |
|---|---|
| 没配 Key 也能发消息，回复很空 | 走本地回退 `local-fallback`（非真实模型）。到 设置 → 模型 配 Key 或 Ollama；确认 Provider/模型启用、已加入 Agent 回退链、Key 已保存；回退链为空或全部无 Key 时不会调用模型。 |
| 401/403/404、无法解析响应、`LLMError error 0`、模型名 / Key 警告 | 检查 Base URL 是根地址（不含 `/chat/completions`）、API 协议与端点匹配、模型 ID 真实存在、Key 填在 API Key 字段并已保存、Provider/模型启用。DeepSeek Anthropic 用 `/anthropic`；Responses 无状态；Ollama 仅 Chat。把 `sk-...` 从「模型名 / 展示名」移到 API Key 字段；模型名应是 `deepseek-chat` 这类 ID。用底部模型面板切一个可用模型验证。**不要截图或提交真实 Key**。 |
| 反复弹文档目录 / 钥匙串授权 | 每次重建 `.app` 都用 ad-hoc 签名会被系统当成新 App。执行 `./scripts/setup_signing.sh` → `./scripts/make_app.sh` → 重新打开，各点一次「始终允许」；换签名身份后需重新授权一次。Release 包与本地签名版本不要混用。 |
| 找不到 Screen Recording / 辅助功能权限，或想控制桌面 App | **Beta 1 未实现 Mac CUA**：不会请求也不会使用屏幕录制/辅助功能权限，不要手动授予。Office 首次使用会请求的「自动化」是 Apple Events，不等同于屏幕录制。 |
| 团队按钮灰 / 提示「不是 Git 仓库」 | App 工作区固定 `~/Documents/HiveHarness`，需在该目录 `git init` 并提交（先配置 `user.name` / `user.email`），或改用 CLI `hive team run --workspace <git-repo>`；还需当前会话不忙、无运行中团队、任务看板有未完成任务。合并前切回 base 分支且已跟踪改动干净。 |
| App 重启后团队不见了 / 不恢复 | 设计如此：运行中团队不会自动恢复；`teams/<id>.json`、worktree 与分支仍在，可刷新查看/审查或重新创建。暂停/恢复只对当前 App 进程内启动的团队生效；CLI one-shot 不能跨进程暂停。 |
| 成本显示 $0 / 未定价 / 预算没拦住 | 先确认 设置 → 成本 的「启用」已打开（默认关，关闭时完全不记账）；`deepseek-flash` 等新模型不在内置价格表 → 标未定价、按 $0；退出 App 编辑 `config.json` 的 `cost.prices` 补价后重启；`--max-unpriced 0` 可拦住。失败运行不计费；团队花费只显示在团队面板、不进成本报表；CLI `--data-dir` 时确认读的是同一账本。 |
| 预算到了 / 自动降级没生效 | 默认超限动作是「暂停」；「切换降级模型」需保存动作与 `fallback_model_id`，且 fallback 在默认回退链/配置中可解析并启用，否则回退为暂停；只切一次、不切回；降级后本次可超预算。新运行仍被预检拦截：提高预算或切换周期（daily / monthly / total）。 |
| SourceKit-LSP 不可用 / 没有自动诊断 | 仅支持 Swift；自动诊断需 设置 → Agent 开关开启（默认开）且 `/usr/bin/sourcekit-lsp` 存在；服务不可用时静默跳过，可用 `diagnostics` 工具手动验证；无 clangd / tsc；手动修改不触发。 |
| 浏览器用不了 | 检查三处：设置 → Agent 的浏览器开关、`.hive/browser.json` 的 `enabled` 与 `allowed_domains`、当前完全控制模式；需 Chrome；只允许 allowlist 内公网地址（不支持 `"*"` / IP / 裸域通配）；每次调用都要审批；配置非法会 fail-closed；无持久会话/下载。详见 9.8。 |
| 自动化不触发 | 仅 App 运行时每 15 秒轮询；需全局开关 + `.hive/automations.json` 的 `enabled` 都为真；首次仅建基线，变化后才触发；错过不补跑；配置非法 fail-closed；固定只读；cron 用本地时区；可在 设置 → 自动化 看上次运行并「立即运行」。 |
| MCP 工具不出现 | `servers.json` 语法合法、`enabled` 正确、保存并重载；工具仅在完全控制模式 + 审批后可见；名称为 `mcp__<server>__<tool>`；服务器启动失败/超时看运行日志，或手动运行命令验证；网关/自动化/团队不暴露。 |
| 任务进度不显示 / 看不到已取消任务 / 团队状态没回写 | Header 的「任务」按钮始终在；只有存在未取消的待办/进行中任务，或本轮仍在运行时才显示 `done/total`；无任务或全部完成且空闲时只显示「任务」。已取消任务不展示、不计入分母（保留在存储/归档）；归档项在看板内「已归档 N」。团队只取当前会话未完成任务、按标题匹配回写，改过的条目可能不被覆盖；冲突选「保留我的 / 采用最新」。 |
| 附件读不到 / 图片无法理解 | 最多 12 个、单个 ≤30MB，超限会跳过；附件复制在 `uploads/`，Agent 需用 `read_file` 读取；图片附件**不会自动作为视觉输入**；PDF 用 `read_pdf`（只读）；Office 用 `office_*`（需完全控制 + 审批 + 已装 Office）；提示 Agent 明确「读取附件」。 |
| 运行日志里找不到某次运行 | 运行日志只显示当前会话、当前人格最近 100 条；切换会话/人格查看。自动化/团队是独立 thread 或独立数据目录，不在当前列表：自动化可从 `automations/state-*.json` 取 runID 后用 `hive trace export --run <runID>`，团队数据在 `team-runs/<task-id>/`。 |
| 无法切换工作区 / 项目不在 `~/Documents/HiveHarness` | Beta 1 App 无工作区切换 UI；把项目放进该目录，或使用 CLI `hive run --workspace <dir>` / `hive serve`（App 网关固定用 App 工作区）。侧栏「工作区」仅打开 Finder。 |
| 发送后无法停止 / 卡住 | Beta 1 无「停止生成」按钮；可拒绝审批（或等 5 分钟审批超时），等待本轮结束；确认无响应时退出重开 App（遗留 `running` 标为 `interrupted`，已落盘内容保留）。CLI 可用 Ctrl+C 结束进程。 |
| 内置帮助搜不到 | 内置帮助只有 18 个主题、离线子串搜索；换成更短关键词（如「回退」「审批」「Keychain」「任务看板」）；更多细节查本文件与各 `docs/`。 |

<a id="commands"></a>
## 13. 命令速查

二进制由 `./scripts/build.sh`（或 `swift build`）生成：`.build/debug/hive`、`.build/debug/HiveHarnessEval`、`.build/debug/HiveHarness`；`./scripts/eval.sh` 是 Eval 的封装。全局选项：`--data-dir PATH`（默认 `~/Library/Application Support/HiveHarness`）、`--keychain-service NAME`（默认 `com.hiveharness.app`；`--data-dir` **不隔离钥匙串**，隔离时两者一起改）。退出码：0 成功；1 失败/门禁失败；2 参数错误。

### 13.1 `hive run` / `hive serve`（CLI、Headless、IDE 桥）

```bash
hive version
hive run --workspace . --message "总结仓库状态" --json
hive run --workspace . --mode chat --message "只读问答" --jsonl
hive run --workspace . --mode sandbox --approval prompt --message "..."
# serve：仅 127.0.0.1；chat 默认只读可无 token；sandbox 必须 token（≥16 字符）
hive serve --workspace . --mode chat --port 8787
HIVE_SERVE_TOKEN="$(openssl rand -hex 24)" hive serve --workspace . --mode sandbox --port 8787
```

- `run` 默认 **sandbox**（可写工作区、`run_command` 策略 + Seatbelt、审批类工具非交互拒绝）；`--mode chat` 只读；**`--mode full` 明确拒绝**（无 UI 审批，完全控制请用 App）；`--approval prompt` 仅在 TTY 逐次询问（`y`=一次、`a`=允许、其它=拒绝），默认 deny；`--json` 输出最终 outcome，`--jsonl` 输出 NDJSON 事件流（`chunk/tool/plan/context/fallback/limit/finished/outcome/error`）；省略 `--message` 可从 stdin 读；`--thread ID` 可续会话，默认随机。复用 AgentLoop、运行台账、规则、repo map、hooks（若全局开启）、checkpoint；`chat` 用只读白名单（不写文件/不跑命令/不写记忆/不派子代理）；tool trace 含原始 arguments/result，可能含敏感内容。
- `serve` 端点：`GET /health`（无鉴权，只返回 basename/mode 等）、`POST /v1/run`、`POST /v1/run/stream`（NDJSON，最后 `outcome`）；chat 默认无 token 但带 token 时需 Bearer；sandbox 无 token 一律 403、错 token 401；非交互无审批、外部工具拒绝；无 CORS。它是自有 JSON/NDJSON 接口，**不是** OpenAI 兼容；App 内「网关」才是 OpenAI 兼容。

### 13.2 团队、trace、成本、Capsule、供应链

```bash
# 团队
hive team run --workspace <git-repo> --task "后端: 实现 API" --task "前端: 实现页面" --concurrency 2 --budget 5 --json
hive team list | hive team review <team-id> | hive team merge <team-id> <task-id> --strategy abort|prefer-branch|prefer-base
# 可观测性
hive trace list [--persona assistant] [--limit 20] [--json]
hive trace export --run <RUN_ID> --out trace.json [--format otlp|jsonl] [--json]
hive trace export --thread <THREAD_ID> --persona assistant --out trace.json
hive cost report [--period daily|monthly|total] [--json]
hive cost gate --period daily --max-spent-usd 5 --max-single-run-usd 1 --max-unpriced 0 [--json]
# Handoff Capsule
hive capsule export --workspace . --thread <threadID> --persona assistant \
  --goal "完成 XX" --plan "步骤" --decision "决定" --artifact /path/file [--dsh-dir ~/.dsh] [--json]
hive capsule import <capsule.md> [--workspace .] [--thread <id>] [--json]
hive capsule preview <capsule.md> | hive capsule list [--data-dir PATH]
# 供应链
hive supplychain audit [--skills DIR] [--plugins DIR] [--strict] [--json]
hive supplychain stamp <skill-or-plugin-dir> --kind skill|plugin [--source marketplace] [--sign] [--json]
hive supplychain verify <dir> --kind skill|plugin [--json]
hive supplychain trust --public-key BASE64 [--json]
hive supplychain quarantine <dir> [--kind skill|plugin] --reason "..." [--json]
hive supplychain restore <quarantine-id> [--force] [--json] | hive supplychain list-quarantine
```

- `team`：`run` 为一次性进程，为每个 `--task "Title: prompt"` 建 worktree/分支并跑 sandbox agent；不自动合并/推送；`run --json` exit 0 仅当 `status=completed && failedCount=0`；`review` 只读；`merge` 成功/无改动 exit 0，冲突/失败 exit 1；暂停/恢复/取消通过 App 或 `TeamCoordinator` API，CLI one-shot 不支持跨进程控制。
- `trace` / `cost`：`trace` 的 `--run` 优先，否则 `--thread` + `--persona` 取最新；找不到 exit 1；`--out` 省略则输出到 stdout；`--json` 仅输出导出元数据（不污染 trace 文件）；不联网发送。`cost` 的 `--period` 覆盖配置；`gate` 阈值至少给一个、等于阈值通过、任一失败 exit 1；依赖已启用账本。
- `capsule`：`export` 生成 DSH Handoff 兼容 Markdown + 同名控制面 JSON（`capsules/`、`handoffs/state/`）；`--dsh-dir` 才复制到 DSH 目录；`import` 新建 HIVE 线程（首条 user 为 continuation prompt）；`--goal/--plan/--decision/--artifact` 可多次；只采样最近 3 user + 5 assistant，控制面需人工策展；不含完整工具输出；导入不自动重建 TaskPlan。
- `supplychain`：`audit` 默认只在有 tampered 时 exit 1；`--strict` 还要求无 untrusted/unsigned/unstamped/high-risk；`verify` 仅 `valid` 时 exit 0；`stamp --sign` 用本地钥匙串生成 Ed25519 并默认本地信任该 key；`trust` 手工信任第三方公钥；`restore` 原路径冲突需 `--force`。

### 13.3 `HiveHarnessEval`（Eval 2.0）

```bash
./scripts/eval.sh capture <run-id> [case-name]          # 从已完成运行捕获回归用例
./scripts/eval.sh capture-failure <failed-run-id>       # 失败运行 → requireCompleted 回归用例
./scripts/eval.sh run [--gate-pass-rate 0.8]            # 离线回放（不调用模型）
./scripts/eval.sh rerun --workspace /tmp/hive-eval-ws --trials 2 \
  --models deepseek-chat,ollama-flint --judge-model default \
  --gate-pass-rate 0.8 --gate-pass-power-k 0.64 --json  # 真实重跑 / A-B / pass@k / pass^k
./scripts/eval.sh report [--json] | ./scripts/eval.sh list
```

- 数据：`~/Library/Application Support/HiveHarness/evals/`（`cases.json`、`results.json`、`suite-report.json`）；`--workspace` 对 `rerun` 必填，建议临时/专用目录（提示词可能写文件），默认 sandbox；非交互审批一律拒绝；rerun 走成本 Governor。
- `--models` 的模型必须在默认 Agent 回退链中；pass@k = k 次至少一次成功，pass^k = `(c/n)^k`；LLM judge 由 case 的 `judgeRubric` / `judgeMinScore` 控制，解析失败 fail-closed；judge 费用单独记账、不计入 `trial.costUSD`。限制：顺序执行无并行 trial、无断点续跑、无 cases 编辑 UI、无内置 CI workflow；`capture-failure` 仅接受非 completed 运行。详见 [EVAL_V2.md](EVAL_V2.md)。

<a id="feedback"></a>
## 14. 反馈、已知限制与后续路线

### 14.1 反馈

- 渠道：GitHub Issues（[JohnWick6999/HIVEs-Harness/issues](https://github.com/JohnWick6999/HIVEs-Harness/issues)）或 Release 讨论；请先搜是否已有同类问题。
- 有效报告请带：Beta 版本（v0.1.0-beta.1）、macOS 版本与芯片、复现步骤/期望与实际、相关 `run_id` 与错误文案、是否使用本地 Ollama/团队/浏览器等；**不要贴 API Key、Token、完整 `config.json` 或未脱敏的运行日志/工具参数**；截图前打码。安全问题不要公开贴出利用细节或凭据；先私下联系维护者后再披露。功能建议请注明日常场景与当前限制，便于排期。

### 14.2 已知限制（Beta 1 摘要）

| 领域 | 当前限制（完整见各 docs） |
|---|---|
| App 与安装 | Beta 1 预构建为 arm64、未公证、无自动更新；App 工作区固定 `~/Documents/HiveHarness`，无切换工作区 UI；无 iOS/Web 端、无云同步、无多账号 |
| 对话 | 无「停止生成」按钮；附件图片不自动作为视觉输入；无全局搜索/命令面板；对话与记忆按人格隔离；运行日志仅列当前会话/人格最近 100 条 |
| 团队 | 需要 Git 仓库与未完成任务；App 重启后运行中团队不恢复；worktree/分支不自动清理；合并后不跑测试/CI；软预算只在新任务前检查；不并入 App 成本报表；最多 4 任务；创建后不可改参数 |
| 成本 | 价格是估算且可能过期，新模型（如 `deepseek-flash`）默认未定价按 $0；失败运行不计费；COST-2 只切一次、不切回、可能超本轮预算；账本无轮转；无账单 API |
| 自动化 / Hooks | 仅 App 运行时 15 秒轮询、不补跑；自动化只读；cron 日与周为 AND；文件监听按轮询；Git 仅监听 HEAD；Hooks 同步、无变量、无管道、不注入模型上下文 |
| 浏览器 / MCP | 浏览器无跨调用持久会话/登录态、禁下载、不支持 iframe/contenteditable/文件上传、无视觉理解、Chrome 不在 Seatbelt；MCP 仅完全控制 + 审批、不在网关/自动化/团队中；MCP 服务器以用户权限运行 |
| 产物 / 供应链 | 台账不覆盖纯 shell 写出的文件、>50MB 跳过、默认 30 天不可在 UI 改；Capsule 非无损、DSH 侧自动发现未接线；供应链安装不自动盖章、无 PKI/吊销、权限仅声明式、审计手动 |
| 平台能力 | **Mac CUA 未实现**：不能控制本机 App，不会请求屏幕录制/辅助功能权限；SourceKit 仅 Swift，无 clangd/tsc/pyright/quick fix；Eval 无并行 trial/断点续跑/编辑器 UI；无开机自启、无后台 daemon（Automations 随 App 运行）；无本地数据库加密与云备份；无强制推送/自动合并/自动 push；无内置编辑器；无 Developer ID 签名/公证/自动更新；未经第三方安全审计 |

### 14.3 后续路线（不承诺时间）

- **近期增强（已有明确缺口）**：停止生成；团队恢复与 worktree 自动清理、合并后验证/CI 门禁；成本多级降级/自动切回与按任务路由；模型组管理 UI；OTLP 推送/collector 与 UI trace viewer；附件视觉输入；DSH 自动发现。
- **M3 平台化（探索）**：可选远程执行器（SSH/Docker/CI）、端到端加密同步、Web/移动只读控制面、团队策略包；Slack/飞书/企业微信/Notion/Linear/Webhook connectors；本地视觉/演示/语音多模态；按任务/隐私/成本路由本地与云模型；可视化 workflow builder（先评估）。
- **明确不做 / 保持差异化**：不强制云；不默认开放宿主机 shell/网络；不执行任意 Cordis/TS 插件代码（保持声明式 + 权限清单/签名/隔离）；不把拖拽画布当核心；优先把 Agent 循环做可靠。详见 [ROADMAP.md](../ROADMAP.md) 与 [AGENT_GAP_ANALYSIS.md](AGENT_GAP_ANALYSIS.md)。

<a id="help-consistency"></a>

## 15. 帮助文档与「设置 → 帮助」的一致性

**两级帮助，同一产品口径**：

| | 设置 → 帮助（内置） | 本文 `docs/USER_GUIDE.md` |
|---|---|---|
| 形态 | 编译进 App 的 18 个主题（Swift 内嵌 Markdown），完全离线 | 仓库内完整离线手册，随源码与 Release 版本化 |
| 入口 | 设置（常用）→ 帮助；左侧分类索引 +「搜索设置或问题」 | README 文档表 / 仓库 `docs/`；任意 Markdown 阅读器 |
| 适合 | 快速查一个设置、一个报错 | 首次安装、系统学习、团队/成本/安全/备份与排错 |
| 搜索 | 对标题、摘要、分类、关键词列表与正文做**不区分大小写的子串匹配**；空搜索按分类列出全部；无结果显示提示；选中主题后底部「查看故障排查」可跳转 | 用编辑器的页内查找，或按本目录锚点跳转 |

**内置帮助覆盖的 18 个主题**：快速开始；模型与连接（Provider/协议/模型参数/回退链/推理强度/上下文与用量）；Agent 标签页；工作模式与审批；工具链与后台任务；**实用工具与在线增强（Beta 新增）**；对话缩略轨；产物预览与代码 Diff；外观与效率；故障排查；**Beta 0.1.0 日常使用与已知限制**；**首次引导与本地账号**；**使用条款与隐私边界**；数据/密钥与本地存储等。

**如何保持一致（维护与发版流程）**：

- 内置帮助**不读取**本文件（无网络、无磁盘加载），两者是并行维护的两份内容：内置帮助负责 App 内可搜索的简明答案，本文负责完整手册与边界说明；互为补充，不互相替代。
- 术语统一：界面「安全」= 文档 `sandbox`；「对话」= `chat`；「完全控制」= `full`；「Agent 回退链」= 默认模型组；「预测任务面板」= 任务看板；「产物」（对话中可预览的交付文件）≠「产物台账」（开发者选项里的独立索引）。
- 发版前同步校对三处：`Sources/HiveHarness/Views/HelpSettingsView.swift`（内置帮助）、本文件、`README.md` / `docs/*.md`；涉及设置分组、默认值、版本号、入口位置、默认关闭项的变化优先更新。内置帮助适合放「怎么用」，本文额外承载「默认值、Beta 边界、限制与回退方案」。
- 若发现冲突：以 App 实际界面与源码为准，并在 Issue 指出两处不一致。Beta 1 内置帮助是简明版，部分细节（默认值、团队/成本/浏览器等新功能的完整限制）只在本文与 `docs/` 展开；旧版内置帮助把 `sandbox` 称作「沙箱」，界面现称「安全」，两者是同一模式。

> 反馈文档问题：在 Issue 中注明章节与版本；欢迎同时给出内置帮助与本文件的修改建议。

<a id="onboarding-local"></a>
## 16. 首次启动引导、本地账号与条款确认

### 16.1 首次启动：3 步引导

首次进入（或检测到本地账号 profile 但配置文件丢失，疑似重装）会显示引导 Sheet（`820×650`）：

1. **了解功能**：对话与工具、任务看板、worktree 团队、本地与可审计；可点右上「跳过引导」直接跳到条款确认（但条款必须确认）。
2. **可选本地账号**（推荐但可跳过）：
   - 不是云账号：无手机号/邮箱/密码、不联网；只保存在本机工作区 `.hive/local-account/account.json`。
   - 填显示名（例如 `Beta Tester`）→「创建本地账号并继续」；或「跳过本地账号，继续」。
   - 若检测到本机已有账号快照（如卸载重装后）：显示「检测到本机已有本地账号：<显示名>」→「恢复设置并继续」应用快照中的模型/外观/成本等非敏感设置；也可「改用新账号」。
3. **使用条款与隐私确认**：必须勾选「我已阅读并同意《使用条款》与《隐私说明》，理解这是 Beta 测试版…」后，「同意并进入 HIVE's Harness」才可点击。完整文档：[TERMS.md](TERMS.md) · [PRIVACY.md](PRIVACY.md)。

- 引导不可通过 Esc 关闭；完成/同意后写入本机 UserDefaults `hive.onboarding.v1.completed`，之后不再展示。
- 侧栏底部显示名：有本地账号用其显示名，否则显示「HIVE User」（**不再显示 macOS 系统用户名**；截图/公开内容更安全）。

### 16.2 本地账号保存什么、不保存什么

| 保存（非敏感设置快照） | 不保存 |
|---|---|
| 模型 / 提供商 / 回退链 / Agent 偏好 | API Key / Gateway Token（只在 Keychain；profile 写入前清空 token） |
| 外观：主题、玻璃强度、侧栏宽度、用量栏等 | 聊天记录、记忆、工作区文件 |
| 成本策略 / 预算设置 | 成本账本、运行日志、产物 |
| 显示名与创建/更新时间 | 密码/邮箱/手机号（根本不收集） |

- 路径：`~/Documents/HiveHarness/.hive/local-account/account.json`；工作区被改/换机可手动复制该文件（**仅非敏感设置**，勿公开含私有 Base URL 的配置）。
- 保存时机：首次创建时保存当前设置；之后模型/Agent/成本等配置保存时若「自动保存设置到本地账号」开启会自动更新；外观变化可在 设置 → 本地账号 点「保存当前设置到本地账号」或切换页面时手动保存。
- 卸载重装：只要 `~/Documents/HiveHarness/` 保留，重装后首次引导会检测到账号文件并允许恢复（或 设置 → 本地账号 → 从本地账号恢复设置）；**API Key 不恢复**（仍在 Keychain，需要时由系统授权读取）。
- 管理：设置 → 常用 → **本地账号**：查看路径、重命名、自动保存开关、保存/恢复、在 Finder 中显示、删除（只删快照，不影响 Key/工作区）。

### 16.3 使用条款与隐私说明

- 完整条款：[docs/TERMS.md](TERMS.md)（Beta 按现状提供、GPL-3.0、合规使用、第三方服务/费用、责任限制等）。
- 隐私说明：[docs/PRIVACY.md](PRIVACY.md)（本地数据、何时离开本机、Keychain、在线工具、MCP/网关、数据删除）。
- 引导与设置中的确认只是必要告知；**不同意条款请停止使用并删除本软件**。
