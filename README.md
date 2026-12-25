<p align="center">
  <img src="docs/assets/icon-256.png" alt="HIVE's Harness 应用图标" width="112" height="112">
</p>

<h1 align="center">HIVE's Harness</h1>

<p align="center">
  <strong>中文</strong> ｜ <a href="README.en.md">English</a> ｜
  <a href="https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html">HTML 帮助（中文）</a> ｜
  <a href="https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html">HTML Help (English)</a>
</p>

<p align="center">
  <strong>本地优先、可审计的 Swift 原生 macOS Agent。</strong><br>
  模型配置与密钥、记忆、运行台账与产物留在本机；从对话、计划到受控执行，每一步都有记录可查。
</p>

<p align="center">
  <a href="https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1"><img src="https://img.shields.io/badge/release-v0.1.0--beta.1-f59e0b?style=flat-square" alt="Release: v0.1.0-beta.1"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-1f2937?style=flat-square&amp;logo=apple&amp;logoColor=white" alt="Platform: macOS 14+">
  <img src="https://img.shields.io/badge/language-Swift-F05138?style=flat-square&amp;logo=swift&amp;logoColor=white" alt="Language: Swift">
  <img src="https://img.shields.io/badge/tests-408%20tests%20%2F%2083%20suites-2ea44f?style=flat-square" alt="Tests: 408 tests in 83 suites">
  <img src="https://img.shields.io/badge/privacy-local--first-0b7285?style=flat-square" alt="Privacy: local-first">
  <img src="https://img.shields.io/badge/license-GPL--3.0-3b82f6?style=flat-square" alt="License: GPL-3.0">
</p>

> [!NOTE]
> **首个公开测试版 `v0.1.0-beta.1`。** 已完成 M1「可信编码闭环」（N1–N5）与 M2「自动化与可观测」（N6–N12），并交付 UX-1、OBS-1、COST-2；全量测试基线为 **408 tests in 83 suites passed**。Beta 阶段接口、配置格式与界面仍可能调整，高风险能力默认关闭，请先在独立工作区试用，并阅读[已知限制](#已知限制beta)。

**HIVE's Harness** 是一个可在 macOS 上直接运行的本地 Agent 工作台：多模型对话、工具调用、工作区命令沙箱、任务计划、并行 worktree 团队、长期记忆、私有评测与运行审计都在一个 Swift 原生应用内完成。它不把数据或密钥默认交给云端，也不默认开放宿主机执行——高风险能力需要在设置中显式开启，并受审批、策略与沙箱约束。

项目前身为 Python 版 [ShizukuAgent](https://github.com/windbreake/ShizukuAgent)，本仓库为 Swift 原生重写，内部代码名 `HiveHarness`。

## 为什么是 HIVE

- **本地优先，不把云端当默认。** 对话、记忆、运行台账、产物快照与成本账本保存在本机；API Key 进入 macOS Keychain；支持 Ollama 本地模型与 OpenAI 兼容 / Responses / Anthropic Messages 协议。
- **可审计，而非黑盒执行。** 每次运行记录模型、工具、审批、诊断与成本事件，支持回放、Context Bill 来源账单以及 OTLP / JSONL trace 导出；成本有独立账本和 CI 门禁。
- **受控执行贯穿设计。** 三档工作模式、审批租约、工作区命令沙箱（Seatbelt + 策略白名单）、受控浏览器、SSRF / DNS pinning 与 taint 外发守卫；高风险能力默认关闭。
- **为长任务与编码闭环而建。** 预测任务面板、文件级 Checkpoint / Rewind、Git / PR 工作流、仓库地图与 SourceKit-LSP 诊断、产物台账，以及基于 worktree 的并行 Agent 团队。
- **开放扩展，但保持克制。** MCP、Skills 自进化与版本回滚、43 个内置插件卡片与 GitHub / ModelScope 来源、声明式插件工坊；HIVE 不执行第三方插件代码，保持可审查的扩展边界。

## 界面预览

| 截图 | 说明 |
|:---:|---|
| ![对话主界面](docs/assets/screenshots/01-chat.png) | **对话主界面**：流式回复、工具调用轨迹、推理强度与底部用量状态。 |
| ![任务入口与 popover 看板](docs/assets/screenshots/02-task-capsule.png) | **任务入口**：Header 右侧「任务」按钮在有任务时显示完成进度；点击打开 popover 紧凑看板（336 pt 宽，任务多时内部滚动）。 |
| ![预测任务看板](docs/assets/screenshots/03-task-board.png) | **任务看板**：按「本轮 / 下一轮 / 后续」组织任务；已取消项隐藏，低频操作收敛到「更多」菜单；Agent 通过 revision 合并更新。 |
| ![模型设置](docs/assets/screenshots/04-models.png) | **模型设置**：多提供商与协议、Keychain API Key、本地 Ollama 接入。 |
| ![团队面板](docs/assets/screenshots/05-team.png) | **团队面板**：基于 worktree 的并行 Agent 任务、分支、状态、审查与合并。 |
| ![成本面板](docs/assets/screenshots/06-cost.png) | **成本面板**：周期预算、按模型汇总、未定价提示与最近记录。 |
| ![首次启动引导](docs/assets/screenshots/07-onboarding.png) | **首次启动引导**：3 步了解功能 → 可选本地账号 → 使用条款/隐私确认；本地账号可跳过。 |
| ![本地账号](docs/assets/screenshots/08-local-account.png) | **本地账号（本机）**：显示名 + 非敏感设置快照；卸载重装可恢复；API Key 不入快照。 |
| ![工具设置](docs/assets/screenshots/09-tools.png) | **工具**：6 个实用工具开关 + 可选在线增强（Jina/Tavily，默认关闭）。 |
| ![English UI](docs/assets/screenshots/12-chat-en.png) | **English（默认）**：引导内可选 English / 中文；主界面、任务看板、设置导航、工具、本地账号、帮助入口双语。 |
| ![HTML Help](docs/assets/screenshots/13-help-en.png) | **帮助与文档**：软件内精简帮助 + HTML 完整文档入口 + 话题深链；设置项旁 `?` 直接跳到 HTML 对应 anchor。 |
| ![折叠侧栏](docs/assets/screenshots/14-sidebar-collapsed.png) | **折叠侧栏**：会话图标隐藏默认箭头、底部头像与上方 40×36 图标同一中线（修复偏左）。 |
| ![HTML 帮助在 Safari 中](docs/assets/screenshots/15-html-help.png) | **内置 HTML 帮助（Safari 实测）**：随 App 离线内置、样式/图片/视频完整；`?` 经同目录 anchor 页跳转到 `index.html#tools`。 |

## 演示视频

[![HIVE's Harness Beta 演示视频](docs/assets/media/hive-beta-demo-poster.png)](docs/assets/media/hive-beta-demo.mp4)

<video controls poster="docs/assets/media/hive-beta-demo-poster.png" width="100%">
  <source src="docs/assets/media/hive-beta-demo.mp4" type="video/mp4">
</video>

若页面未渲染内嵌视频，请[直接打开或下载演示视频（MP4）](docs/assets/media/hive-beta-demo.mp4)。画面以当前 Beta 版本为准，功能细节以正文与文档为准。

## 核心能力

完整功能清单、状态与逐项边界见 **[docs/FEATURES.md](docs/FEATURES.md)**。以下是当前 Beta 的主线能力。

### 首次启动、本地账号与工具

- **首次启动 3 步引导**：功能概览 → 推荐但**可跳过**的本地账号 → 使用条款/隐私确认（必须勾选）。本地账号不是云账号（无密码/邮箱/手机号、不联网），只在 `~/Documents/HiveHarness/.hive/local-account/account.json` 保存显示名与非敏感设置快照；卸载重装可一键恢复。**API Key 不入快照**，仍只存 Keychain。详见 [USER_GUIDE §16](docs/USER_GUIDE.md#onboarding-local)。
- **工具设置（常用 → 工具）**：新增 6 个本地实用工具（`calc`、`json_query`、`datetime`、`hash_text`、`diff_text`、`regex`），支持总开关与逐项开关、按需暴露。
- **可选在线增强（默认关闭）**：`web_extract`（Jina Reader 可免 Key / Tavily 需 Key）与 `online_search`（Tavily）；Key 按 provider 分槽存 Keychain，仅用官方固定 HTTPS 端点，遵循外部执行审批 + taint 重审；启用前请阅读隐私说明。调研与限制见 [TOOLS_RESEARCH.md](docs/TOOLS_RESEARCH.md)。
- **设置**：开发者选项默认折叠（点击展开）；`本地账号` 管理创建/恢复/重命名/删除；侧栏折叠态图标对齐修复（会话菜单隐藏默认箭头，统一 40×36；底部头像同中线）。
- **完整中英切换（默认 English）**：首次引导顶部可选 English / 中文；`设置 → 外观 → 语言` 可切换，**无需重启即时生效**。全部 App 界面均已双语：所有设置页（主题/安全模式/模型切换/Agent/Cost/Team/开发者选项…）、审批、任务看板、菜单、占位符、错误/提示、关于与帮助落地页。模型指令型内置人格正文、第三方目录数据与用户/模型生成内容除外。GitHub README 与 HTML 文档均提供中英互链。
- **HTML 帮助与 `?` 深链**：随 App 离线内置 `docs/help/{en,zh}/index.html`（Safari 兼容：按语言打包资源 + 同目录 anchor 跳转；GitHub Pages 同步）；软件内 `设置 → 帮助` 有「打开完整帮助」入口与话题直达；工具、在线增强、本地账号、语言、外观、模型、团队、成本、新手引导等选项旁 `?` 跳到对应 anchor（Safari 实测 `#tools`）。

### 对话与交互

- 流式对话、多会话、分支、撤销、SSE 与工具调用轨迹；Markdown、代码块复制、管道表格与附件卡片。
- `ask_user` 主动澄清：真正暂停工具循环，支持 2–4 个问题的向导、推荐项与自由补充，可配置「关闭 / 平衡 / 积极」三档提问偏好。
- 自适应上下文与 Context Bill：按模型匹配上下文窗口，展示最近一次请求的来源账单；底部状态条显示 token、缓存命中、模型轮次与工具调用次数。
- 对话轮次轨、可调侧栏（200–360pt）、会话重命名 / 归档 / 恢复 / 删除；空白会话只在发送首条消息后落库。
- 产物预览：HTML 使用 WKWebView，PDF / Office / 图片使用 QuickLook，文本与代码使用内置查看器；可配置在右侧边栏、独立窗口或系统默认应用中打开。

### Agent 工具与受控执行

- 内置工具覆盖文件读写与精确编辑、`glob` / `grep`、PDF、Microsoft Office、网页检索、任务计划、记忆、技能、子代理与 MCP。
- 三档工作模式（对话只读 / 安全写工作区 / 完全控制），配合审批租约与审批事件台账；外部写入与外部执行需明确批准。
- `run_command` 在 macOS Seatbelt 沙箱中运行 `.hive/policy.json` 白名单命令：默认禁网、凭据路径拒读、越界写拒绝；`shell` 仅在完全控制模式可用。
- 项目规则层级（`HIVE.md`、`AGENTS.md`、`CLAUDE.md`、`.hive/rules/`）与仓库地图 / 符号搜索；SourceKit-LSP 真实诊断在写入 Swift 后自动回填。
- 文件级 Checkpoint / Rewind 与 Git / PR 工作流：每轮记录工作区文本快照，可从运行日志查看行级 diff 并恢复单文件或整轮（冲突默认拒绝覆盖）；branch、stage、commit、worktree、push 与 PR 全程进入审批与审计，从不 force push，不自动提交或推送。
- 受控浏览器（Chrome headless + CDP）：域名 allowlist、逐动作强制审批、Fetch 全拦截、隔离 profile、禁止下载，支持声明式多步交互。

### 任务与团队

- 预测任务面板：Agent 用 `todowrite` 给出本轮 / 下一轮 / 后续任务；支持用户实时编辑、优先级、上下移动、批量操作与 revision 合并。
- UX-1 任务入口：Header 右侧「任务」按钮在存在未完成（或运行中）任务时显示 done/total 进度并高亮，点击打开 336pt 宽的 popover 紧凑看板（超过 2 个可见任务内部滚动）；无任务或全部完成且空闲时仅保留轻量入口，不显示进度、不占顶部布局。
- 子代理与后台任务：单子代理、2–4 并行只读集群、后台长任务；重启后未完成任务标记为「已中断」，可手动重试，不自动续跑消耗 API。
- worktree 并行团队：每任务独立 worktree / 分支，并发 2–4，支持暂停 / 恢复 / 取消、软预算、自动提交、合并前审查与冲突策略，并回写 TaskPlan。
- 产物台账与 Handoff Capsule：产物按版本 / hash / blob 归档并可恢复；支持 DSH 兼容 Capsule 的导出与导入（`hive capsule`）。

### 模型与成本

- 多提供商、模型组回退与模型管理 UI；三种 API 协议：Chat Completions（默认）、Responses、Anthropic Messages。
- 本地 Ollama 自动发现、一键接入并设为首选，本地与云模型同面板切换；上下文窗口自动适配，也可手动覆盖。
- 推理强度 5 档（关闭 / 低 / 中 / 高 / 极高），映射到 DeepSeek `thinking` / `reasoning_effort` 等真实请求字段；稳定前缀与缓存感知的 token 统计。
- 成本 Governor：本地价格表、JSONL 账本、日 / 月 / 总报表、运行前预算门禁与运行中超限暂停；COST-2 可选自动切换降级模型，实际累计成本入账。
- Eval 2.0：真实重跑、pass@k / pass^k、A/B 模型对比、LLM judge、失败→回归用例与 CI 门禁；OBS-1 提供 `hive cost report | gate` 成本门禁。

### 知识与记忆

- Memory v2：自动捕获先进入待复核收件箱；采纳 / 忽略、规范化去重，来源、置信度与检索次数可审计。
- 检索为 FTS5 trigram 词法命中 + 字符向量余弦 + 置信度 / 时间衰减 / 使用次数加权；`search_memory` 支持分页，注入收据写入 Context Bill。
- 记忆可归档 / 恢复 / 删除；30 天未复核的自动记忆自动归档；删除会话时未复核记忆随之清理，已启用 / 手动 / 归档记忆保留并解除来源会话。
- 项目规则按目录就近覆盖；`repo_map` / `symbol_search` 提供增量代码库地图与符号定位；Context Bill 分项展示系统提示、记忆、技能索引、任务面板、规则、仓库地图、历史、工具结果与工具定义等来源。

### 扩展与自动化

- MCP：stdio 与 Streamable HTTP，`servers.json` 管理，工具以 `mcp__<server>__<tool>` 注册；仅完全控制模式经审批调用。
- Skills 自进化：轨迹反思、patch 优先、风险扫描、使用遥测、30 天归档；覆盖前自动备份历史版本，支持一键回滚与 `_ledger.jsonl` 审计。
- 插件市场：43 个内置卡片，支持 GitHub / ModelScope 来源、链接导入、批量安装、校验与更新；兼容 Claude / DSH 的声明式清单与仓库结构。
- 声明式插件工坊：用 `plugin.json` + `SKILL.md` 组合技能包或 MCP 连接器，支持校验、安装与导出 `.hiveplugin.json`；不执行第三方代码、hooks 或 commands。
- 本地 Hooks 与 Automations（默认关闭）：Hooks 在 run / tool / file / git 事件上运行受控命令；Automations 支持 cron、文件变化与 Git HEAD 触发的只读 Agent。
- `hive` CLI 与网关：`hive run`（chat / sandbox、`--json` / `--jsonl`）、`hive serve`（仅 127.0.0.1 的 JSON / NDJSON 桥）以及应用内 OpenAI 兼容只读网关（Bearer Token + 只读工具白名单）。

### 可观测与安全

- 运行台账记录模型、工具、审批、压缩、诊断、成本等事件；支持回放、问答回看、JSON 导出、失败轮次恢复与工具轨迹持久化。
- OBS-1：`hive trace export | list` 导出 OTLP JSON / JSONL（脱敏、截断）；`hive cost report | gate` 与 Eval 门禁可接入 CI。
- 凭据：API Key、网关 Token 与供应链签名密钥保存在 macOS Keychain，不写入 `config.json` 或仓库；项目不包含任何真实 API Key。
- 审批：10 分钟租约按「工具 + 目标」限定，切换模式 / 会话 / 重启后失效；浏览器动作与读取不可信网页后的联网请求强制逐次审批。
- 供应链：`.hive-supplychain.json` 哈希 / 权限清单、Ed25519 本地签名与信任库、篡改检测、隔离与恢复；声明式插件不执行第三方代码。
- 密钥卫生：`./scripts/check_secrets.sh` 与 `--history` 扫描当前树和完整历史，GitHub Actions 持续执行；`scripts/install_git_hooks.sh` 可安装本地 pre-commit / pre-push 扫描。

## 快速开始

### 运行要求

- **macOS 14 或更高版本**。Beta Release 仅提供 **Apple Silicon（arm64）** 预构建包；不提供 Intel 预构建。
- 从源码构建需要 Xcode 27.1（或可编译 Swift 6.2 的完整工具链）；`Package.swift` 使用 Swift tools 6.2。
- 零第三方包依赖：仅使用 Foundation、Swift Concurrency、系统 SQLite3、Security、CryptoKit 等系统框架。

### 下载 Beta Release

在 [Releases · v0.1.0-beta.1](https://github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1) 下载 `HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip`（macOS 14+ · Apple Silicon / arm64）；文件名与 SHA256 以 Release 页面为准。

- Beta 构建**未经过 Apple 公证**。首次打开可能被 Gatekeeper 拦截；确认来源并核对 Release 页面提供的 SHA256 后，可在 Finder 中右键 App →「打开」。
- 若 App 确被隔离且你信任其来源，也可移除隔离属性：

  ```bash
  xattr -dr com.apple.quarantine /path/to/HiveHarness.app
  ```

  该命令仅适用于你确认来源可信、且文件确实带有 `com.apple.quarantine` 标记的情况；不要对来源不明的构建执行。
- 若 Release 暂未提供构建产物，请按下节从源码构建。

### 从源码构建

```bash
git clone https://github.com/JohnWick6999/HIVEs-Harness.git
cd HIVEs-Harness
./scripts/build.sh
./scripts/make_app.sh
open build/HiveHarness.app
```

`make_app.sh` 会优先使用本机稳定签名身份；若尚未创建，可先运行 `./scripts/setup_signing.sh`，生成仅用于本机的 `HIVE's Harness Local Signing` 自签名证书，使文档目录与钥匙串的 TCC 授权跨重建保留。该证书不是 Developer ID，也不代表公证。

### 命令行

```bash
swift build
.build/debug/hive version
.build/debug/hive run --workspace . --message "总结仓库状态" --json
```

`hive run` 默认使用 sandbox 受控工作区，`--mode chat` 为只读；`--mode full` 会被拒绝（headless 没有交互审批）。`hive serve` 仅监听 `127.0.0.1`，sandbox 模式必须提供至少 16 字符的 Bearer token（`--token` 或 `HIVE_SERVE_TOKEN`）。完整参数、事件格式与安全边界见 [docs/HEADLESS.md](docs/HEADLESS.md)。

### 首次使用

1. 打开 App → **设置 → 模型**：选择 API 协议，填写 Base URL、模型名与 API Key；Key 仅保存在 macOS Keychain。也可在「本地模型（Ollama）」中接入本机模型，无需 API Key。
2. 选择人格与工作模式。建议先从「对话」或「安全」模式开始，确认工作区后再按需启用「完全控制」与高风险能力。
3. 在聊天中直接提问；涉及外部写入或命令时按提示审批。`设置 → 帮助` 提供内置文档，完整操作说明见[用户指南](docs/USER_GUIDE.md)。

数据默认位于 `~/Library/Application Support/HiveHarness/`（数据库、配置、运行台账、成本账本、产物与检查点）与 `~/Documents/HiveHarness/`（工作区、人格、技能、插件）；CLI 可用 `--data-dir` 隔离数据目录。完整清单与本地签名说明见 [docs/FEATURES.md](docs/FEATURES.md)。

## 安全与隐私

- **本地数据**：对话、记忆、运行台账、产物与成本数据默认保存在本机；API Key、网关 Token 与供应链签名密钥存入 macOS Keychain，不写入 `config.json`；仓库不包含任何真实 API Key。
- **受控执行**：工作区命令走 `.hive/policy.json` 白名单 + macOS Seatbelt，默认禁网、拒绝凭据路径读取与越界写；`run_command` 仅接受单一简单命令，任意 shell 只在完全控制模式经审批可用。
- **最小权限与审批**：三档工作模式、10 分钟审批租约（按工具 + 目标限定）；浏览器动作、taint 后的联网请求强制逐次审批；浏览器、Hooks、Automations 与成本预算保护默认关闭。
- **网络边界**：`http_get` 通过 DNS pinning 固定公网 IP 并逐跳复验，拒绝私网 / IP 字面量绕过；读取不可信网页后再联网强制重新审批；受控浏览器对全部请求做 CDP Fetch 拦截。
- **扩展安全**：供应链支持 SHA-256 权限 / 哈希清单、Ed25519 本地签名与信任库、篡改检测与隔离恢复；HIVE 不执行插件 TypeScript / handler / hooks / commands。
- **密钥卫生**：`./scripts/check_secrets.sh` 与 `--history` 扫描当前树和完整 Git 历史，GitHub Actions 持续运行；CLI trace 与 Capsule 导出使用启发式脱敏并截断 detail。

**明确未做**：Mac Computer Use、Developer ID 签名 / Apple 公证 / 自动更新、第三方安全审计、供应链 PKI / 吊销 / 在线签名验证，以及 Linux / 容器执行后端均不在 `v0.1.0-beta.1` 范围内。完整说明见[已知限制](#已知限制beta)。

## 已知限制（Beta）

- **发布与平台**：未提供自动更新通道；Beta 构建未做 Apple 公证。本地自签名仅用于稳定 TCC / Keychain 授权，不是可信发布签名。未进行第三方安全审计或渗透测试。
- **Mac CUA 与浏览器**：尚未实现控制本机 App 的 Computer Use；受控浏览器仅限 Chrome headless，无跨调用持久会话 / cookie，下载全部禁止，Chrome 本身不在 Seatbelt 内。
- **沙箱与执行**：命令沙箱仅覆盖 macOS Seatbelt 下的单一简单命令；`shell` 仍是宿主机执行（完全控制 + 审批）；不支持 Linux / 容器后端。
- **供应链与自动化**：供应链为本地 TOFU 信任，无 PKI、吊销或在线验证，安装 / 更新不自动盖章；Automations 仅在 App 运行时轮询、不补跑错过的 cron；Hooks 同步执行且不支持变量插值。
- **团队与评测**：团队要求当前工作区是 Git 仓库；合并后不自动跑测试 / CI，不自动清理 worktree，App 重启后不自动恢复运行中的团队；真实付费模型 Eval / A-B 需自行提供模型与预算，无并行 trial。
- **可观测与成本**：trace 仅离线导出，不自动推送 OTLP / collector，无 UI viewer；成本是按价格表估算，失败 / 取消运行的 token 未记账；COST-2 仅单次降级，无多级 fallback / 自动切回。
- **质量边界**：CI 目前只运行密钥扫描，构建与测试以本机结果为准；实时依赖 smoke 默认跳过；SwiftUI 界面没有自动化 UI 测试；真实付费模型不在自动化测试中调用。

逐模块的完整边界（含 `docs/` 各文档的 Known limitations）见 **[docs/FEATURES.md](docs/FEATURES.md#13-已知限制beta)**。

## 架构

HIVE's Harness 是一个单一 Swift Package，零第三方依赖；App、CLI 与评测 runner 共用同一套 `HiveHarnessCore` 引擎。

```text
.
├── Package.swift
├── Sources/
│   ├── HiveHarnessCore/      # 共享引擎与领域模块
│   ├── HiveHarness/          # macOS SwiftUI App（Views/：对话、设置、任务、团队、产物…）
│   ├── HiveHarnessCLI/       # hive 命令行入口（run / serve / trace / cost / capsule / supplychain / team）
│   └── HiveHarnessEval/      # 私有回放评测与 Eval 2.0 runner
├── Tests/HiveHarnessCoreTests/
├── docs/                     # 模块设计、验收记录与示例配置
├── scripts/                  # build / test / make_app / eval / check_secrets / signing
└── .github/workflows/        # secret scan CI
```

- `HiveHarnessCore` 只依赖 Apple 系统框架（Foundation、Swift Concurrency、SQLite3、Security、CryptoKit、Network、LocalAuthentication 等）；`HiveHarness` 只负责 SwiftUI 界面与系统集成。
- 核心按领域拆分：`Agent/`（AgentLoop、上下文、任务计划、审批、Hooks / Automations、诊断、仓库索引、运行台账）、`Tools/`（内置工具、策略与沙箱）、`Workbench/`（文件与 Git）、`LLM/` 与 `Gateway/`、`Storage/`、`Cost/`、`Eval/`、`Observability/`、`Artifacts/`、`SupplyChain/`、`Team/`、`Browser/`、`MCP/`、`Skills/`、`Marketplace/`、`Plugin/`、`Persona/`、`Config/`。
- 运行数据写入本机 SQLite 与 `~/Library/Application Support/HiveHarness/` 下的 JSON / JSONL；CLI 与评测可用 `--data-dir` 指向独立目录。

更详细的数据位置、存储格式与模块归属见 [docs/FEATURES.md](docs/FEATURES.md)。

## 测试与质量

```bash
./scripts/test.sh
# 408 tests in 83 suites passed
```

- **构建**：`./scripts/build.sh`（自动选择完整 Xcode 工具链）。
- **密钥扫描**：`./scripts/check_secrets.sh` 与 `./scripts/check_secrets.sh --history`；GitHub Actions 在 push / PR 时运行全历史扫描。
- **真实环境 smoke（默认跳过，按需显式开启）**：
  - `HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests`：在临时 Swift 包中经 Seatbelt 执行 `swift test`，网络拒绝。
  - `HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests`：默认 `http_get` 经固定公网 IP 访问 `https://example.com`。
  - `HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser`：真实 Chrome headless 验收（DOM / 截图与 httpbin 表单提交）。
  - `HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests`：需要本机 Ollama 与本地模型。
- **其他验收**：SourceKit-LSP 真实诊断在本机工具可用时随测试运行；CLI smoke 覆盖 `hive run --json / --jsonl`、`hive serve`、鉴权与 `--mode full` 拒绝；Eval、capsule、supplychain、team 的 CLI 路径各有 smoke 记录（见 [docs/M2_ACCEPTANCE.md](docs/M2_ACCEPTANCE.md)）。
- **Beta 前 CUA 真实验收**：隔离 QA Bundle + 本地 Ollama 下模拟真实用户，发现并修复 12 类问题（含 P0 团队页崩溃、重启后工具历史渲染、任务看板布局）；详见 [docs/BETA_QA_REPORT.md](docs/BETA_QA_REPORT.md)。
- **Beta 质量边界**：CI 目前只包含密钥扫描，构建与测试以本机结果为准；Chrome / Ollama 等真实依赖测试默认跳过；真实付费模型重跑与 A-B 需自行提供模型与预算；SwiftUI 界面没有自动化 UI 测试；尚无第三方安全审计。

## 文档

| 文档 | 说明 |
|---|---|
| [用户指南（首个 Beta）](docs/USER_GUIDE.md) | 安装、首次引导/本地账号、配置、界面操作、条款/隐私与排障 |
| [使用条款](docs/TERMS.md) · [隐私说明](docs/PRIVACY.md) | Beta 使用条款、数据边界、本地账号与第三方服务说明 |
| [工具调研](docs/TOOLS_RESEARCH.md) | 主流 Agent 工具对照、在线工具 API 对比、推荐与缺口 |
| [HTML 帮助（中文）](https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html) · [HTML Help (English)](https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html) | 专业双语静态帮助站（随 App 离线内置；也可在 `docs/help/` 本地打开） |
| [功能矩阵](docs/FEATURES.md) | 完整能力清单、状态、数据位置与 Beta 已知限制 |
| [路线图](ROADMAP.md) | 已完成基线、下一步与明确不做 |
| [M2 验收汇总](docs/M2_ACCEPTANCE.md) | N6–N12、UX-1、OBS-1、COST-2 的验收与遗留 |
| [Beta 真实用户 QA 报告](docs/BETA_QA_REPORT.md) | CUA 实测流程、12 类问题与修复、未覆盖项 |
| [日用就绪度评估](docs/DAILY_USE_READINESS.md) | 当前能否日用、Beta 前置修复与剩余 P0 |
| [开发者选项与隔离 QA](docs/DEVELOPER_OPTIONS.md) | 常用/开发者分组、HIVE_* 隔离变量、发布检查 |
| [v0.1.0-beta.1 发布说明](docs/RELEASE_NOTES_v0.1.0-beta.1.md) | 下载、未公证安装、亮点、已知限制 |
| [能力差距分析](docs/AGENT_GAP_ANALYSIS.md) | 与主流 Agent 的对照与下一阶段策划 |
| [命令沙箱](docs/COMMAND_SANDBOX.md) | N1：策略文件、Seatbelt 边界、审批与限制 |
| [项目规则](docs/PROJECT_RULES.md) | N2：规则来源、优先级、预算与信任模型 |
| [文件检查点](docs/FILE_CHECKPOINTS.md) | N3：快照、diff、恢复与冲突保护 |
| [Git / PR 工作流](docs/GIT_WORKFLOW.md) | N4：审批、参数校验与限制 |
| [安全收尾（N5）](docs/SECURITY_N5.md) | 网关 Token、DNS pinning、taint 外发守卫 |
| [Hooks](docs/HOOKS.md) | N6a：事件、matcher、审批与审计 |
| [Automations](docs/AUTOMATIONS.md) | N6b：cron / 文件 / Git 触发与只读执行 |
| [仓库地图](docs/REPO_INDEX.md) | N7a：符号索引、支持语言与预算 |
| [诊断 / LSP](docs/DIAGNOSTICS.md) | N7b：SourceKit-LSP 与自动诊断回填 |
| [受控浏览器](docs/BROWSER.md) | N8：allowlist、逐动作审批、CDP 拦截与交互步骤 |
| [CLI / Headless](docs/HEADLESS.md) | N9：`hive run`、`hive serve`、JSON / JSONL 与安全边界 |
| [成本 Governor](docs/COST_GOVERNOR.md) | N10a + COST-2：价格表、预算门禁与自动降级 |
| [Eval 2.0](docs/EVAL_V2.md) | N10b：重跑、pass@k / pass^k、A/B、LLM judge 与 CI 门禁 |
| [产物台账与 Handoff](docs/ARTIFACTS_HANDOFF.md) | N11a：ArtifactLedger 与 DSH 兼容 Capsule |
| [供应链安全](docs/SUPPLY_CHAIN.md) | N11b：哈希 / 权限清单、Ed25519、隔离与恢复 |
| [worktree 团队](docs/TEAM_WORKTREES.md) | N12：并行 Agent、合并审查与团队面板 |
| [任务面板 UX](docs/TASK_PANEL_UX.md) | UX-1：Header 任务入口 / popover 看板与显示策略 |
| [可观测性与 CI](docs/OBSERVABILITY.md) | OBS-1：OTLP / JSONL trace 与成本 CI 门禁 |
| [图标与品牌](docs/DESIGN_ICON.md) | 「蜂巢之门 / The Hive Gate」应用图标、品牌标识与生成方式 |
| 示例配置 | [policy](docs/policy.example.json) · [hooks](docs/hooks.example.json) · [automations](docs/automations.example.json) · [browser](docs/browser.example.json) |

## 路线图

- **已完成**：M1「可信编码闭环」N1–N5；M2「自动化与可观测」N6–N12；UX-1 任务入口 / popover 看板；OBS-1 可观测性与成本 CI 门禁；COST-2 超限自动切换 / 降级。
- **当前**：首个公开测试版 `v0.1.0-beta.1`，重点验证真实工作流、文档与稳定性。
- **后续方向（探索，不承诺时间）**：Mac Computer Use 与同意边界、OTLP 推送 / collector 与 OTel metrics / logs、多级成本降级与按任务路由、DSH Handoff 自动发现、团队自动恢复 / 清理 / CI 门禁、可选远程执行器与渠道连接器、多模态等。

详细排期与验收标准见 [ROADMAP.md](ROADMAP.md)；规划 / 未做清单见 [docs/FEATURES.md](docs/FEATURES.md)。

## 贡献

HIVE's Harness 处于早期公开 Beta，反馈与问题报告优先于大规模重构。

- **反馈与 Bug**：通过 [GitHub Issues](https://github.com/JohnWick6999/HIVEs-Harness/issues) 提交，附 macOS 版本、复现步骤与相关日志（请先脱敏）。
- **Pull Request**：欢迎聚焦的小改动。提交前请运行 `./scripts/build.sh`、`./scripts/test.sh` 与 `./scripts/check_secrets.sh`（含 `--history`）；涉及安全边界或权限模型变更时，请说明威胁模型与测试覆盖。
- **安全报告**：请勿在公开 Issue 中披露可利用细节、真实 API Key 或私有数据；优先通过仓库维护者的私下渠道联系。
- **不要提交**：真实 API Key / Token、个人邮箱或私有路径、私有工作区内容，以及截图或日志中的凭据。

## License

本项目以 **GPL-3.0** 发布，完整条款见 [LICENSE](LICENSE)。再分发或商用前请阅读许可证原文；如对授权有疑问，请通过 Issue 联系维护者确认。

HIVE's Harness（内部代码名 `HiveHarness`）是 Python 版 [ShizukuAgent](https://github.com/windbreake/ShizukuAgent) 的 Swift 原生重写；当前仓库为 [JohnWick6999/HIVEs-Harness](https://github.com/JohnWick6999/HIVEs-Harness)。
