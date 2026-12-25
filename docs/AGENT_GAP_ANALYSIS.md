# HIVE vs 主流 Agent：能力差距与下一阶段开发策划

> 日期：2026-12-26
> 方法：基于本仓库已实现代码/测试与公开产品文档做功能面对齐；竞品迭代很快，本表用于定位差距，不作为采购或法律结论。所有竞品能力以文中链接的公开文档为准。
> 配套路线图：[ROADMAP.md](../ROADMAP.md)

## 1. 一句话结论

**HIVE 的强项是本地优先、可审计、长任务状态与私有评测；最大短板是“把代码改对并交付”的工作闭环。**

HIVE 已经拥有不少主流 Agent 仍不擅长的能力：预测任务面板、Context Bill、Memory v2 复核收件箱、运行台账/事件回放、私有回放评测、本地 Ollama 自动接入、插件/技能/MCP。

但主流编码 Agent 的核心循环是：

```text
项目规则/代码库理解 → 计划 → 编辑 → 运行命令/测试 → 看 diff → 提交/PR → 继续修复
```

HIVE 目前在“运行命令（默认 sandbox 禁止 shell）→ 文件级回滚 → Git/PR”这一段明显偏弱。下一阶段应先补这个闭环，而不是继续堆聊天功能。

## 2. 对照对象与参考文档

**编码 Agent：** Claude Code、OpenAI Codex、Cursor、Cline、OpenHands、GitHub Copilot coding agent。
**通用/平台型 Agent：** Devin、Manus、Dify / Coze（不同类别，仅作能力参照）。

参考（2026-12-26 检索）：

- [Claude Code 官方文档](https://docs.anthropic.com/en/docs/claude-code)；[社区手册（v2.1.83：Hooks / Checkpoints / Agent Teams / IDE / Web / Computer Use）](https://raw.githubusercontent.com/ThamJiaHe/claude-code-handbook/refs/heads/main/docs/claude-code-guide.md)
- [OpenAI Codex Manual](https://developers.openai.com/codex/codex-manual.md)（AGENTS.md、CLI/IDE/云、code review）
- [Cursor Subagents 文档](https://cursor.com/docs/subagents)（后台/并行子代理、Browser 子代理）；[Cursor Docs](https://cursor.com/docs)
- [Cline docs：per-tool policies、checkpoints、auto-approve、CLI](https://docs.cline.bot/skill.md)
- [OpenHands Agent Canvas](https://docs.openhands.dev/openhands/usage/agent-canvas/overview)（本地/Docker/VM/Modal/Cloud 后端）；[Automations](https://docs.openhands.dev/openhands/usage/automations/overview)
- [Devin Advanced Capabilities](https://docs.devin.ai/zh/work-with-devin/advanced-capabilities)（托管 Devins、并行工作流、Playbooks、知识库）
- [Manus Features Overview](https://manus.im/docs/features/overview)（Wide Research、Slides、云端隔离浏览器）
- [GitHub Copilot coding agent](https://docs.github.com/en/copilot/concepts/copilot-surfaces/copilot-on-github)；[Agentic code review](https://docs.github.com/en/copilot/concepts/agent-capabilities/agent-powered-workflows-and-operations/code-review)
- Dify/Coze：可视化 Agent/Workflow 平台（不同类别；不把“拖拽画布”当作 HIVE 的直接必补项）

## 3. 能力对照

图例：✅ 强/已形成闭环 ｜ ◐ 有基础但缺口明显 ｜ — 基本缺失/非当前范围

| 维度 | HIVE 当前 | 主流编码 Agent | 主流通用/平台 Agent |
|---|---|---|---|
| 入口形态 | ◐ 原生 macOS App；本地 OpenAI 网关（只读对话） | ✅ CLI + IDE + 桌面 + Web/云端任务 | ✅ Web/云、Slack、浏览器、部分 CLI |
| 项目指令/规则 | ◐ 人格、Skills、系统提示；无仓库级规则 | ✅ `AGENTS.md` / `CLAUDE.md` / Rules，按目录就近覆盖 | ◐ Playbooks / 知识库 / 项目配置 |
| 代码库理解 | ◐ `glob`/`grep`/`read` + 上下文压缩；无符号索引/LSP | ✅ 代码库索引、符号/LSP 诊断、@上下文 | ◐ 主要靠检索/浏览器/文件系统 |
| 命令执行/沙箱 | ◐ 三档 WorkMode + 审批租约；`shell` 仅完全控制模式，默认 sandbox 不能跑测试；无 OS 级沙箱 | ✅ 工作区命令/测试 + 沙箱/容器/云执行、权限模式 | ✅ 云端沙箱/VM、终端/浏览器工具 |
| 编辑/回滚 | ◐ `write_file`/`edit_file` + diff 浮窗；无文件级 Checkpoint/Rewind | ✅ 每轮 Checkpoint、内联 diff、回滚文件/轮次 | ◐ 云端快照/回滚，因产品而异 |
| Git / PR | ◐ 工作台 status/diff；无 branch/commit/PR/Review | ✅ Git 工作流、commit/PR/CI、PR review、Agent Merge | ✅ GitHub/Slack 集成、PR 交付 |
| 任务规划 | ✅ 预测任务面板、轮次、优先级、用户实时编辑、revision 合并、批量/归档 | ◐ TODO/Plan 模式、Agent Teams 任务协作 | ◐ 计划/Playbook/Workflow |
| 并行/多代理 | ◐ 单子代理、2–4 集群、后台任务、只读隔离；无 worktree 隔离/合并 | ✅ 后台/并行子代理、worktree、Agent Teams | ✅ 托管并行 Devins、Wide Research |
| 记忆/上下文 | ✅ Memory v2（复核、FTS5、注入收据、衰减、归档）+ Context Bill + 压缩摘要 | ◐ 会话记忆、Rules、@上下文、压缩 | ◐ 知识库/长期记忆/项目知识 |
| Skills/插件/MCP | ✅ 自进化 Skills、市场、MCP（stdio+HTTP）、技能版本 | ✅ Skills/Plugins/MCP/Hooks/Rules | ✅ 工具/插件/工作流节点/MCP |
| 本地模型/隐私 | ✅ Ollama 自动发现、本地与云同面板、本地优先、Keychain | ◐ 多数以云为主；部分支持 BYO/本地端点 | — 多数云托管 |
| 可观测/审计 | ◐ 运行台账、事件回放、Context Bill、用量；无 OTel 导出/预算硬闸 | ◐ 企业审计/日志/用量，深度因产品而异 | ◐ 平台日志/用量/团队管理 |
| 评测 | ◐ EvalLab 离线捕获/确定性评分/CLI；无实时重跑、A/B、pass^k | — 通常不内置私有回归评测 | ◐ 平台 eval/观测，或依赖第三方 |
| 自动化/触发器 | — 仅后台子代理任务；无 hooks/scheduler/文件/Git 触发 | ✅ Hooks、Automations、定时/事件/云任务 | ✅ 定时/事件工作流、Slack/Webhook |
| 浏览器/Computer Use | — 仅 WKWebView 预览；Mac Computer Use 在 P2 | ✅ Browser 子代理、计算机使用、截图 | ✅ 云端浏览器、电脑操作、Wide Research |
| 多模态/产物 | ◐ 已有 Office(Word/Excel/PowerPoint)/PDF/HTML/图片预览；视觉模型能力已识别；无浏览器截图/语音/视频/AI 演示设计 | ◐ 截图/图像输入为主，因产品而异 | ✅ Slides/视频/图片/浏览器；Manus 强 |
| CLI/IDE/团队/云 | — 仅原生 App + 只读网关；无 CLI/IDE 扩展/团队/云 | ✅ CLI、IDE 扩展、团队策略、云任务 | ✅ 云、团队、渠道（Slack/飞书等） |
| 权限/供应链安全 | ◐ 路径沙箱、SSRF 防护、审批租约；无 per-project 允许/拒绝规则、OS 沙箱、插件签名/权限清单 | ✅ 权限模式/allowlist/沙箱（因产品而异） | ◐ 组织策略/审批/连接器权限 |

## 4. 关键差距（按用户价值排序）

### P0 — 不补就无法成为可靠编码 Agent

1. **工作区受控命令执行 + 细粒度策略**
   - 现状：`WorkMode.sandbox` 禁止 `shell`；只有 `full` 能跑测试，且是整个宿主机执行。用户为了跑 `swift test` / `npm test` 必须切到完全控制。
   - 对标：编码 Agent 把“运行命令/测试/看错误”作为默认循环；Cline 有 per-tool policies，OpenHands 有 Docker/VM/Cloud 后端，Codex/Claude Code 有权限与工作区执行。
   - 目标：工作区级 `run_command` 沙箱（macOS Seatbelt / 可选容器适配），工作区读写、网络默认关闭/allowlist、环境变量清洗；项目级命令 allowlist（例如 `swift test`、`npm test`）自动批准，越界/联网/外部写入需审批；结构化 stdout/stderr/exit/timeout，写入运行台账和任务面板。
   - 这是后续所有编码工作流的前置。

2. **项目级指令与规则层级**
   - 现状：只有人格/Skills/全局系统提示；仓库里没有 `AGENTS.md` / `CLAUDE.md` / `.hive/rules` 的自动加载与就近覆盖。
   - 对标：Codex `AGENTS.md`、Cursor Rules、Claude Code 项目指令、Cline Rules/Workflows。
   - 目标：`.hive/rules/*.md`、`HIVE.md`、`AGENTS.md`、`CLAUDE.md` 按目录层级加载，最近者优先；来源/token 进入 Context Bill；可在设置中查看/启用/禁用；规则只读、不自动执行命令。

3. **文件级 Checkpoint / Rewind**
   - 现状：持久化的是会话/运行台账；`write_file`/`edit_file` 后只有 diff 浮窗，没有“回滚本轮/该文件”。
   - 对标：Claude Code Checkpoints、Cline Checkpoints、Cursor 变更检查点。
   - 目标：每轮开始前记录工作区 manifest 与受影响文件内容（内容寻址 shadow store，Git 仓库优先利用 Git 状态）；每轮结束展示修改清单；可从运行日志/产物栏恢复单文件或整轮；保留期与 GC 可配置；不替代 Git，但保证 Agent 可逆。

4. **Git / PR 工作流**
   - 现状：工作台仅 `git status` / `git diff`；无分支/提交/PR/Review。
   - 对标：Codex/Claude Code/Cursor/Copilot 的提交、PR、代码评审；Copilot Agent Merge 处理 CI/冲突。
   - 目标：UI + 工具支持 branch、worktree、stage/commit、PR 草稿/创建（调用 `gh` 或 GitHub MCP）、PR review 摘要；push/PR 必须显式审批；无远端时先支持本地 commit/diff；保留审计事件。

### P1 — 从“能改代码”升级到“可规模化交付”

5. **Worktree 隔离的并行代理 + 共享任务板**
   - HIVE 已有子代理集群/后台任务，但子代理只读隔离、无独立工作树/合并审查；不能安全并行改文件。
   - 对标：Cursor 后台/并行子代理、Devin 托管并行 Devins、Claude Code Agent Teams、OpenHands 多会话/自动化。
   - 目标：2–4 个编码 agent 在独立 worktree 运行；共享预测任务面板作为任务板；预算/并发/暂停恢复；合并前 diff 审查与冲突解决；所有写入有审批租约与运行台账。

6. **Hooks + Automations（本地可编程触发器）**
   - 现状：只有会话内后台任务，无事件触发/定时/文件监听/Git hook。
   - 对标：Claude Code Hooks、OpenHands Automations、各类 Agent 的 schedule/event 工作流。
   - 目标：事件 `run.start` / `tool.before` / `tool.after` / `file.write` / `test.finish` / `git.commit`；动作可执行受控命令/提示/通知；本地 scheduler（cron/文件监听/Git hook）；默认关闭、需授权、写审计；不引入云依赖。

7. **仓库索引 / 符号 / LSP 诊断**
   - 现状：`grep`/`glob`/`read`；无符号索引、引用图、诊断回填；大仓库靠模型翻文件，token 浪费且易漏改。
   - 目标：增量 repo map + 符号索引（优先利用 Swift SourceKit / 本机 LSP，缺省回退 ripgrep/tree-sitter 不引入重依赖）；诊断作为 test/编辑反馈进入 AgentLoop；Context Bill 增“仓库地图”分项。

8. **受控浏览器 / Computer Use**
   - 现状：WKWebView 仅用于预览，不是 Agent 工具；Mac CUA 停留在 P2 路线。
   - 对标：Cursor Browser 子代理、Claude Code Computer Use、OpenHands/Devin/Manus 浏览器与电脑操作。
   - 目标：先做带域名 allowlist/逐动作审批/截图+DOM 摘要/下载隔离的受控浏览器工具（WKWebView 或本机 CDP）；再接 macOS AX 的 Computer Use（独立任务与 P2 安全边界）；所有网页内容视为不可信数据，不能直接驱动高风险动作（与 SSRF/taint 路线合并）。

9. **CLI / Headless / IDE 桥接**
   - 现状：仅 macOS App 与只读 OpenAI 网关；脚本、CI、IDE 内无法驱动完整 Agent。
   - 对标：Claude Code/Codex/Cline/OpenHands 的 CLI/IDE/CI 入口；OpenHands 的 Agent Server API。
   - 目标：`hive run --workspace --json` 无头 CLI（复用 AgentLoop/台账/审批策略）；`hive serve` JSON-RPC/HTTP 供 VS Code/Xcode 扩展或 CI 调用；事件流 JSONL 可导出；保留本地 Token/预算/审批闸；与现有本地网关区分“只读聊天”和“受控工作区执行”。

10. **Eval 2.0 + 成本/预算 Governor**
    - 现状：EvalLab 离线；用量可看但没有单价/硬预算/自动停；模型回退无成本策略。
    - 目标：真实模型重跑/A-B、`pass^k`、LLM judge、失败→回归用例；价格表、运行前预算、超限暂停/切换、按任务成本报表；OpenTelemetry/JSONL trace 导出；CI 门禁（先警告，后阻断）。

11. **插件/规则/MCP 供应链安全**
    - 现状：市场安装校验、审批租约、路径沙箱；无 manifest 权限、签名/发布者、网络 egress 声明、隔离执行。
    - 目标：插件/技能权限清单（文件/网络/命令/MCP）、哈希/签名、隔离与回滚、来源审计；HIVE 只执行声明式插件，不运行任意 Cordis/TS——这条差异化应保持并写明。

12. **产物台账与会话 Handoff/Capsule**
    - 现状：产物有预览/Office/PDF/HTML；无独立产物版本/来源/hash/保留期；HIVE 会话 handoff 仍弱（DSH 已有控制面/阈值/telemetry）。
    - 目标：产物与 run/tool/来源/版本绑定；清理会话不丢产物索引；HIVE 会话 Capsule 与 DSH Handoff 格式互通；可导出/导入（脱敏）。

### P2 — 平台化/探索（保留本地优先护城河）

13. **可选远程/团队面**：本地默认不变；可选 SSH/Docker/CI runner、端到端加密同步、团队策略包、Web/移动只读控制面；不要强制云。
14. **多模态/演示/语音**：本地 qwen4 视觉闭环（截图/图片→工具）、在现有 Office/PPTX 能力之上的 AI 演示设计、视频、语音输入；依赖本地算力与隐私路由。
15. **渠道/连接器**：Slack/飞书/企业微信/Notion/Linear/Webhook；与其抄 Dify/Coze 画布，不如提供声明式 connector + 可编程 automations；等前序策略/沙箱成熟再做。
16. **可视化工作流画布**：明确非当前优先项。HIVE 的差异化是本地原生、可审计、可编程、长任务；拖拽画布不是核心护城河。

## 5. 下一阶段开发策划

### 里程碑 M1「可信编码闭环」（下一版，优先；预计 2–3 周，按现有迭代节奏拆 4 个可提交切片）

| ID | 交付 | 验收（必须自动化） |
|---|---|---|
| N1 ✅ | 工作区命令沙箱 + 策略引擎（Seatbelt 优先，容器适配可选） | sandbox 模式可跑白名单测试命令；网络默认关闭、越界读写/外部路径/危险命令被拒；结构化事件进运行台账；不破坏现有 282 测试 |
| N2 ✅ | 项目指令/规则层级（`.hive/rules`、`HIVE.md`、`AGENTS.md`、`CLAUDE.md`） | 嵌套目录最近规则优先；Context Bill 显示规则来源/ token；规则无法触发自动执行 |
| N3 ✅ | 文件级 Checkpoint / Rewind | 写入后可从运行日志恢复单文件/整轮；非 Git 工作区可用；保留/GC 有测试；不破坏用户未提交改动 |
| N4 ✅ | Git/PR 工作流 | 临时仓库测试 branch/commit/diff；PR 创建走显式审批与 mock `gh`；无远端时仅本地操作；审计事件完整 |
| N5 ✅ | 安全收尾（并入 M1） | DNS pinning、gateway token 入 Keychain、http_get taint/egress 约束；N1 的网络策略复用；文档 [SECURITY_N5.md](SECURITY_N5.md) |

依赖顺序：**N1 → N2 → N3 → N4**；N5 可与 N1 并行，先做网络/凭据边界。

### 里程碑 M2「自动化与可观测」（M1 后）

- N6 Hooks + 本地 Automations（N6a ✅ 事件 hooks；N6b ✅ cron/文件/Git 自动化调度）
- N7 仓库索引/符号/LSP 诊断（大仓库 token 与正确率）
- N8 受控浏览器（先浏览器，后 Mac Computer Use）
- N9 `hive` CLI / JSONL / Agent Server / IDE 桥
- N10 Eval 2.0 + 成本预算 Governor + OTel/trace 导出
- N11 产物台账 + HIVE Capsule/DSH Handoff 互通 + 插件权限/签名清单（与 N8 安全模型联动）

### 里程碑 M3「并行与平台化」（探索）

- N12 worktree 并行 agent 团队（共享任务板、合并/冲突 UI、预算/并发/暂停恢复）
- N13 可选远程 runner / 加密同步 / Web 控制面 / 渠道 connector
- N14 视觉/演示/语音多模态闭环（AI 演示设计在现有 Office/PPTX 基础上增强）
- N15 视觉化 workflow builder（评估后再定，不作为近期承诺）

## 6. 为什么不平均用力

- **不要把 HIVE 做成“又一个云端 IDE”**：主流编码 Agent 的 CLI/IDE/云入口确实强，但 HIVE 的护城河是本地优先 + 可审计 + 任务/上下文/记忆/私有评测 + 本地模型。下一阶段的“云”必须是可选远程执行，不应成为依赖。
- **先把执行闭环补硬**：没有命令执行/规则/回滚/Git，任务面板、Context Bill、EvalLab 的进步无法转化为可靠交付；用户仍要切到完全控制模式或手工回滚。
- **HIVE 已有领先项继续加码**：预测任务面板 → 共享任务板/并行 agent；Context Bill → 规则/仓库地图/成本账单；EvalLab → live A/B/pass^k；Memory v2 → 项目级记忆/团队知识；本地 Ollama → 按任务/隐私/成本路由。
- **安全与权限必须跟新能力一起设计**：Hooks、浏览器、沙箱、MCP、插件市场都是新的执行边界；`http_get`/网关已经建立的“最小权限 + 审批 + 审计”模式应复用，而不是事后补。

## 7. 下一步直接开工建议

1. **N1 工作区命令沙箱**（最高优先；解锁测试闭环）
2. **N2 项目规则**（与 Context Bill 联动，低成本高收益）
3. **N3 文件 Checkpoint**（先写路径白名单 + shadow store）
4. **N4 Git/PR**（在临时仓库与 mock `gh` 上先跑通）
5. 并行做 **N5 安全收尾**（network egress / gateway token Keychain / taint）
6. 然后按 M2 顺序推进 hooks、仓库索引、浏览器、CLI、Eval 2.0

_本文是策划输入，不改变当前已完成/已验收基线；实现时每项仍按 ROADMAP 要求补测试、secret scan、提交记录。_

## 用户反馈跟进（2026-12-26）

- **UX-1 ✅ 自适应任务面板**：任务面板不常驻；无任务/全部完成空闲时隐藏，有任务时header 任务入口（不占顶部布局），点击展开 336pt 紧凑卡片（>2 项内部滚动）；header 快速添加任务；详见 [TASK_PANEL_UX.md](TASK_PANEL_UX.md)。规划为 P0 UX 修复，不改变 TaskPlan/团队联动数据语义。

## 后续增强（2026-12-26）

- **OBS-1 ✅ 可观测性 / CI**：`RunTraceExporter` OTLP JSON/JSONL（确定性 trace/span；gen_ai/tool/approval/diagnostic/cost 属性；脱敏/截断）；`hive trace export|list`；`CostGate` + `hive cost report|gate`（max-spent/max-single-run/max-unpriced 门禁）；详见 [OBSERVABILITY.md](OBSERVABILITY.md)。未做：OTLP HTTP 推送/collector、UI viewer、自动模型切换/降级。

- **COST-2 ✅ 成本超限自动切换/降级**：`cost.on_budget_exceeded = pause|switch`、`fallback_model_id`；switch 时保留本轮工具并切到 fallback 下一轮继续；fallback 缺失回退暂停；实际累计成本（`AgentResult.costUSD/costPriced`）记账；设置 UI；详见 [COST_GOVERNOR.md](COST_GOVERNOR.md)。未做：多级 fallback、自动切回主模型、按任务智能路由。
