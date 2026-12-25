# HIVE 研发路线图

> 最后更新：2026-12-26
> 来源：HIVE 功能/安全审计（2026-12-26）、近期 Agent 领域研究、预测任务面板需求、主流 Agent 竞品差距评估。
> 详细竞品对照与依据见 [docs/AGENT_GAP_ANALYSIS.md](docs/AGENT_GAP_ANALYSIS.md)。
> 所有条目默认要求：`./scripts/build.sh`、`./scripts/test.sh` 通过；提交/推送前 `./scripts/check_secrets.sh` 与 `--history` 通过；App 可启动。

## 已完成基线

| 能力 | 状态 | 交付 |
|---|---|---|
| 持久后台任务台账：重启恢复、手动重试、尝试次数 | ✅ | `aaaf5a2` |
| 审批租约：工具 + 目标 + 10 分钟，切换模式/会话失效；symlink 沙箱修复 | ✅ | `dedccc9` |
| 预测任务面板 MVP：轮次分组、用户实时编辑、Agent 自动更新、revision 合并 | ✅ | `fcabb55` |
| 预测任务面板迭代 2：无计划/空闲也显示面板（可预建计划）、冲突错误内联刷新 | ✅ | `413e46d` |
| 预测任务面板迭代 3a：成功回合自动轮次滚动、完成/取消项归档、失败不滚动 | ✅ | `c39919a` |
| 预测任务面板迭代 3b：上下移动排序、优先级菜单、显式「保留我的/采用最新」冲突选择 | ✅ | `f8999d4` |
| 预测任务面板迭代 3c：批量完成/取消、rev 来源标识、非流式/Gateway 共用计划滚动 | ✅ | `3ad7287` |
| P0-1a 运行恢复：失败轮次用户/部分输出持久化、running→interrupted、恢复全文 checkpoint | ✅ | `8af0fd2` |
| P0-1b 工具轨迹：tool calls/results/reasoning 进入持久历史；运行事件逐条落盘 | ✅ | `79a074b` |
| P0-2a SSRF 与网关：DNS/数字 IP/IPv6/重定向校验、敏感 headers 拒绝、强制 Token、只读工具白名单、gateway 前缀隔离 | ✅ | `5bf1e8a` |
| P1-3a 私有回放评测 Lab：真实运行捕获 golden case、离线确定性评分、CLI 报告 | ✅ | `debf96a` |
| P1-4a Context Bill：请求来源分项/估算 token/压缩摘要/工具定义账单并持久化展示 | ✅ | `ff37ad5` |
| P1-4b Memory v2a：待复核收件箱、采纳/忽略、规范化去重、自动记忆不直接注入 | ✅ | `cf33f29` |
| P1-4c Memory v2b：FTS5 trigram 索引/触发器、active-only 混合检索、置信度微加权 | ✅ | `b057e2d` |
| P1-4d Memory v2c：记忆注入收据（id/预览/检索分/置信度/来源）写入 Context Bill 并展示 | ✅ | `b80af6d` |
| P1-4e Memory v2d：时间衰减/使用权重排序、无损归档/恢复、搜索 offset 分页 | ✅ | `1f6089e` |
| P1-4f Memory v2e：会话删除记忆级联/解绑孤儿来源；30 天未复核自动记忆归档 | ✅ | `aec8cad` |
| P1-4g Memory v2f：管理页搜索框（待复核/已启用/已归档实时过滤） | ✅ | `59436d3` |
| P1-5a 本地模型接入：Ollama 自动发现、一键设为首选、视觉/上下文识别、跨提供商切换、真实 flint live smoke | ✅ | `ca026b4` |
| N1 工作区命令沙箱 + 策略引擎：`.hive/policy.json` 白名单、Seatbelt、默认禁网、敏感读取/越界写拒绝、审批/审计、真实 `swift test` 验收 | ✅ | `ea16df5` |
| N2 项目规则层级：`HIVE.md`/`AGENTS.md`/`CLAUDE.md`/`.hive/rules` 目录就近优先级、安全/预算、Context Bill 来源、设置页查看/开关 | ✅ | `8136db8` |
| N3 文件级 Checkpoint / Rewind：每轮文本快照、内容寻址 blob、diff、单文件/整轮恢复、hash 冲突保护、保留/GC | ✅ | `9e0327f` |
| N4 Git/PR 工作流：只读 review、branch/stage/commit/worktree、push/PR 强制审批、mock gh 测试、Workbench Git 面板 | ✅ | `9a40137` |
| N5 安全收尾：网关 Token 入 Keychain、`http_get` DNS pinning(--resolve + 逐跳复检)、taint 后联网强制重审 | ✅ | `ce0affa` |
| N6a 本地 Hooks：`.hive/hooks.json` 双开关、run/tool/file/git 事件、受控命令+审批+`hook` 台账事件 | ✅ | `ece65e3` |
| N6b 本地 Automations：cron/文件/Git HEAD 触发、本地 15s 轮询、只读执行、state/audit 持久化、设置页 | ✅ | `8f26935` |
| N7a 仓库地图/符号索引：增量缓存、repo map、repo_map/symbol_search 工具、Context Bill repoMap 分项 | ✅ | `753c945` |
| N7b 诊断/LSP：SourceKit-LSP stdio 诊断、`diagnostics` 工具、写后自动诊断回填、`diagnostic` 事件 | ✅ | `6174b1d` |
| N8a 受控浏览器：Chrome headless+CDP、域名 allowlist、逐动作强制审批、Fetch 全拦截、隔离 profile、禁下载、DOM 摘要+截图 | ✅ | `31b7fb1` |
| N8b 浏览器交互：`browser_interact` click/type/press/wait/scroll、步骤校验、审批输入脱敏、真实表单提交 | ✅ | `f0ebfbf` |
| N9 CLI/Headless/IDE 桥：`hive run` JSON/JSONL、`hive serve` HTTP+NDJSON、chat 只读/sandbox+token、复用 AgentLoop/台账 | ✅ | `a617c88` |
| N10a 成本 Governor：价格表+JSONL 账本+周期报表、运行前预算门禁、运行中 pause、设置→成本面板 | ✅ | `a58ef2d` |
| N10b Eval 2.0：真实重跑、pass@k/pass^k、A/B、LLM judge、失败→回归、CI 门禁 | ✅ | `d877b11` |
| N11a 产物台账 + Handoff：ArtifactLedger(版本/hash/blob/保留期/恢复)、DSH 兼容 Capsule 导出/导入、`hive capsule` CLI/UI | ✅ | `c306640` |
| N11b 供应链安全：`.hive-supplychain.json` 权限/哈希清单、Ed25519 签名+信任库、篡改检测/审计、隔离/恢复、CLI/UI | ✅ | `b005416` |
| N12a worktree 团队核心：独立 worktree/分支、并发 2–4、暂停/恢复/取消、软预算、自动提交、合并审查/冲突策略、`hive team` CLI | ✅ | `c6613d3` |
| N12b App 团队面板：用预测任务面板创建团队、状态回写 TaskPlan、暂停恢复取消、审查/合并、进度刷新 | ✅ | `1526107` |
| UX-1 自适应任务面板：无任务隐藏、header 任务入口、按需展开紧凑卡片、header 快速添加 | ✅ | `ea68ac1` |
| UX-1 修复：任务看板入口 SF Symbol 空白→可见 checklist+任务 | ✅ | `c4c98d4` |
| OBS-1 可观测性/CI：trace OTLP JSON/JSONL 导出 + `hive cost report|gate` 成本门禁 | ✅ | `17d7a84` |
| COST-2 成本超限自动切换/降级：`on_budget_exceeded=switch` + fallback 模型、实际成本记账、设置 UI | ✅ | 本轮 |
| DSH 续体插件：`/handoff`、阈值操作条、自动保存、compaction 前快照 | ✅（本地 profile） | `~/Documents/HermesProject/dsh-handoff`，未提交 HIVE 仓库 |

## P0 — 可信执行与不丢数据

### P0-1 持久运行台账与失败恢复
**缺口（审计 F1/F2）**：工具调用/结果/推理不进入持久历史；checkpoint 硬截断 40 条；失败轮次只写 run 记录，用户消息与部分输出丢失；`running` 状态不落盘。

**目标**
- 工具调用、工具结果、reasoning 摘要、部分输出进入可恢复的 turn journal
- 失败/取消/崩溃时保留用户原文与已产出部分；重启可看到“中断/失败”记录
- 取消 40 条硬截断；以摘要 + 全文归档 + 按需检索替代永久丢弃
- 写前日志 / checkpoint 策略与现有 `RunRecorder` 对齐

**已完成（P0-1a）**
- ✅ 失败/流式失败：用户消息 + 部分 assistant 输出写回 checkpoint/chat_records
- ✅ 启动时 running 运行记录 → interrupted，补错误事件
- ✅ 原始 checkpoint 不再 `suffix(40)` 硬截断；请求预算由 ContextManager 控制
- ✅ 失败运行 `replyPreview` 保留部分输出
- ✅ 工具调用/结果/reasoning 写入持久 transcript，并进入下一轮模型请求（跨轮可见）
- ✅ 运行事件逐条回调落盘（工具/步骤间隙崩溃也能保留已完成事件）
- ⏳ 进程被强杀时的流式部分文本（当前失败/取消可恢复，SIGKILL 时只保留已落盘运行事件）
- ⏳ 全文归档检索 UI / 按需引用

**验收**
- 失败轮次后重新加载，用户消息仍存在；部分 assistant 输出可恢复
- 工具轨迹在后续轮次可检索；“压缩后不失忆”
- 崩溃模拟：`running` → `interrupted`，手动恢复
- 新增核心测试；不破坏 243 现有测试

### P0-2 SSRF 与本地网关信任边界
**缺口（审计 F5/F6）**：`http_get` 仅字面量私网判断；DNS/IPv6/十进制 IP/重定向未复检；本地网关默认无 Token，却继承写文件/记忆/子代理工具；流式与非流式工具集不一致。

**目标**
- `http_get`：DNS 解析后私网检查、IPv6/十进制 IP、重定向逐跳复检、禁止危险 headers 默认外发
- 网关：默认强制 Token（空 Token 不允许启动对外监听）；最小工具集；写/记忆/子代理按模式与显式授权开放
- 流式与非流式工具集统一
- README/帮助与真实行为一致

**验收**
- ✅ 私网 host、重定向到私网、IPv6、十进制/十六进制 IP 全部拒绝
- ✅ 空 Token 网关默认不可用；外部请求不能写工作区/记忆/子代理/MCP
- ✅ 网关安全测试与文档更新
- ⏳ 进一步：DNS rebinding/连接目标 pinning；gateway token 迁入 Keychain；`http_get` 读取不可信内容后的 taint 防外泄

### P0-3 运行中审批与网关一致性（审计残留）
- 取消/重试重叠已有 attempts 防重；继续补齐后台任务并发/费用上限、不可见 `subagent_*` 线程清理
- 后台任务结果回填会话/产物索引；任务按会话归属
- gateway、后台任务、MCP 与聊天共享同一审批租约语义

## P1 — 预测任务面板与上下文

### P1-1 预测面板迭代 2（已完成）
- ✅ 空闲/无计划也显示面板，用户可在运行前预建计划
- ✅ revision 冲突错误在面板内显示，可一键刷新
- 新增测试：运行前预建计划进入首轮动态上下文

### P1-2 预测面板迭代 3
- ✅ **自动轮次滚动**：成功回合结束后 round 2→1；完成/取消项归档（保留历史可回看）；失败回合不滚动
- ✅ 同轮次上下移动排序、优先级菜单
- ✅ 冲突显式选择：保留我的(合并重放) / 采用最新
- ✅ 批量完成/取消
- ✅ 面板显示 rev 与最近写回来源（用户/Agent）
- ✅ 非流式 `invoke`、流式 `stream` 与 Gateway 共用 AgentLoop 的计划持久化与成功回合滚动；Gateway 无面板 UI 事件
- ⏳ 真正拖拽排序（当前为同轮上下箭头）；批量操作保留已完成/取消项

### P1-3 私有回放评测 Lab（Agent 研究 #4）
- ✅ 第一版 `EvalLab`：从真实已完成运行捕获 golden case（prompt/persona/required tools）
- ✅ 离线确定性评分：状态、必需/禁止工具、工具错误、审批拒绝、token、回复约束
- ✅ CLI：`scripts/eval.sh capture <run-id> [name]` / `run` / `list` / `report`
- ✅ 真实运行 smoke：捕获 `测试预测任务面板` 并 1/1 通过;报告写入 `Application Support/HiveHarness/evals`
- ⏳ 基于 golden case 的真实模型重跑/候选模型/人格/技能 A/B 对比
- ⏳ `pass^k`、LLM judge、权限违规/恢复能力评分与 CI 门禁
- ⏳ 从真实失败任务批量生成/脱敏 20–50 个回归用例

### P1-4 上下文与记忆
- ✅ **Context Bill（第一版）**：最近一次请求的模型可见来源分项（系统提示/记忆/技能索引/任务面板/摘要/历史/工具结果/工具定义/开销），估算 token 与上下文状态一起持久化，上下文弹层可查看
- ⏳ Context Bill 发送前预览（当前显示最近一次请求）；文件内容来源与本地/云路由标注
- ✅ Memory v2a：自动捕获进入待复核收件箱；采纳后才参与检索/上下文；同内容规范化去重；手动 active 可提升 pending
- ✅ FTS5 trigram + 字符向量混合检索（FTS 命中加权、置信度微加权；FTS 不可用回退）
- ✅ 时间衰减（30 天半衰期，优先最近使用/创建）+ 使用次数微加权
- ✅ 无损归档/恢复：archived 不参与检索/上下文，设置页可恢复或删除
- ✅ `searchMemories` 支持 `offset` 分页
- ✅ 删除会话:未复核自动捕获随会话删除;已启用/手动/归档记忆保留并解除 `source_thread` 孤儿来源
- ✅ 自动过期:30 天未复核的自动捕获记忆在启动时归档(不删除,可恢复)
- ✅ 管理页搜索框:待复核/已启用/已归档实时过滤(本地大小写不敏感子串)
- ⏳ 会话 Handoff：把 DSH 的 Capsule 思路迁到 HIVE 会话续接 + DSH 式安全网（当前 HIVE 已有上下文压缩摘要）
- ⏳ 工具轨迹索引：与 P0-1 台账共用存储，供检索与审计

### P1-5 产物与审计
- 独立产物台账：run/tool/来源、hash、版本、保留期
- 清理会话不丢产物索引；HTML 预览沙箱收紧
- 运行日志 / 导出 / 回放与持久台账对齐

## P2 — 高天花板方向（在 P0/P1 后）

- **Mac Computer Use + 同意边界**：AX + 脱敏截图 + 点击/输入；按 App allowlist、审批、停止热键、完整审计（审计 #10 / 研究 #2；难度高）
- **本地 Custody Firewall / 同意租约推广**：覆盖文件、CLI、MCP、云端 egress；短时 lease、目标粒度、可撤销审计（审批租约已先行）
- **本地资源与成本 Governor**：2–5 个 Agent 的单机调度；预算、并发、暂停/恢复、handoff 接管队列（研究 #5）
- **上下文互通**：MCP、AGENTS.md、Skill/Plugin 任务包导出与导入；所有权归用户（研究 #1/#3）
- **多模态**：音频/视频输入与本地模型路由（先评估成本与隐私）

## DSH Handoff 轨（本地插件）

已完成：
- `/handoff`（new / preview / export / fork / help）
- 65% 阈值操作条、自动保存 Capsule、点击续体自动打开
- `compaction/start` 前快照安全 Capsule
- 用户编辑保护、工具输出/系统提醒过滤、链式标题处理
- ✅ **Goal / Plan / Decisions / Artifacts 控制面**：`/handoff goal|plan|decision|artifact|status|clear` 持久化到 `$DSH_HOME/handoffs/state/`；纳入胶囊、自动保存、compaction 前快照，并复制到新续体会话
- ✅ 控制面测试：`node tests/handoff.test.mjs`（`HANDOFF_CONTROL_PLANE_OK`）与 client harness 通过
- ✅ **阈值可配置 + telemetry**：`/handoff threshold [20–95|reset]` 写入 `$DSH_HOME/handoffs/config.json`，client dock 按配置阈值显示/自动保存；`/handoff telemetry [n]` 查看 JSONL（compaction_start / capsule_saved / handoff_new / handoff_fork / threshold_changed / compaction_error）
- ✅ 阈值/telemetry 测试：`HANDOFF_THRESHOLD_TELEMETRY_OK`；client harness 覆盖 65% 与配置 70% 两种阈值

后续：
1. 真实 compaction 触发下的端到端测试
2. 用私有回放评测比较“继续压缩 / 新建续体”的任务完成质量
3. 若 DSH 侧稳定，再评估与 HIVE Capsule 的格式互通

## 下一阶段开发策划（2026-12-26 竞品差距评估）

> 完整对比矩阵、竞品参考链接与逐项验收见 [docs/AGENT_GAP_ANALYSIS.md](docs/AGENT_GAP_ANALYSIS.md)。
> 结论：HIVE 的强项是本地优先 / 可审计 / 预测任务面板 / Context Bill / Memory v2 / EvalLab / 本地模型；最大缺口是**编码执行与交付闭环**——项目规则、受控命令执行、文件级回滚、Git/PR、并行 worktree、hooks/automations、仓库索引/LSP、CLI/IDE 入口。下一阶段先补闭环，不把 HIVE 做成“又一个云端 IDE”。

### M1「可信编码闭环」（下一版优先，2–3 周，4 个可提交切片）

| ID | 新能力 | 关键验收 | 优先级 |
|---|---|---|---|
| N1 ✅ | **工作区命令沙箱 + 策略引擎**：Seatbelt 优先，容器适配可选；sandbox 模式可跑项目白名单命令；网络默认关闭/allowlist；结构化 stdout/stderr/exit/timeout 进运行台账；文档 [docs/COMMAND_SANDBOX.md](docs/COMMAND_SANDBOX.md) | sandbox 下真实 `swift test` 通过；越界写/敏感读/联网/危险命令被拒；审批与 tool.ok=false 进台账；全量测试通过 | P0 |
| N2 ✅ | **项目指令/规则层级**：`.hive/rules/*.md` + `HIVE.md` + `AGENTS.md` + `CLAUDE.md`，按目录就近覆盖；设置→规则查看/开关；文档 [docs/PROJECT_RULES.md](docs/PROJECT_RULES.md) | 嵌套规则优先级；Context Bill 显示规则来源/token/条数；规则只读、不自动执行；关闭开关生效 | P0 |
| N3 ✅ | **文件级 Checkpoint / Rewind**：每轮工作区 manifest + 受影响文件内容寻址快照；diff 审查；运行日志「文件」页签；恢复单文件/整轮；文档 [docs/FILE_CHECKPOINTS.md](docs/FILE_CHECKPOINTS.md) | 非 Git 工作区可用；保留/GC 可配置；hash 冲突保护不覆盖后续修改；整轮预检/force；自动测试 | P0 |
| N4 ✅ | **Git/PR 工作流**：branch/worktree/stage/commit/PR 草稿与创建（`gh`/GitHub MCP）、review 摘要；push/PR 显式审批；Workbench Git 面板；文档 [docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md) | 真实临时仓库 branch/commit/diff 测试；bare remote push；mock `gh` PR 测试；无远端可本地完成；AgentLoop approval 事件完整；无 force/自动 push | P0 |
| N5 ✅ | **安全收尾**：DNS pinning、gateway token 入 Keychain、`http_get` taint/egress 约束，与 N1 网络策略复用；文档 [docs/SECURITY_N5.md](docs/SECURITY_N5.md) | Token Keychain/迁移失败测试；`--resolve`/重定向私网拒绝/mock+live HTTP；taint 强制 forcePrompt + 租约不复用 + AgentLoop approval 事件 | P0 |

依赖：**N1 → N2 → N3 → N4**；N5 与 N1 并行，优先网络/凭据边界。

> **M1 状态（2026-12-26）：N1–N5 全部完成并验收。**

### M2「自动化与可观测」（M1 后）

- **N6a ✅ 本地 Hooks**：`run.start` / `run.finish` / `run.error` / `tool.after` / `file.write` / `git.commit` 事件；`.hive/hooks.json` + 全局 `hooksEnabled` 双重默认关闭；受控 `run_command` + 审批 + `hook` 台账事件；文档 [docs/HOOKS.md](docs/HOOKS.md)
- **N6b ✅ 本地 Automations**：cron 定时/文件监听/Git post-commit(HEAD) 触发；本地 15s 轮询、默认关闭、只读执行、run ledger + state/audit.jsonl；设置→自动化 UI；文档 [docs/AUTOMATIONS.md](docs/AUTOMATIONS.md)
- **N7a ✅ 仓库地图/符号索引**：增量 repo map + 符号提取（Swift/Python/TS/Go/Rust/…；启发式正则，非 AST）；`repo_map`/`symbol_search` 只读工具；Context Bill `repoMap` 分项；文档 [docs/REPO_INDEX.md](docs/REPO_INDEX.md)
- **N7b ✅ 诊断/SourceKit-LSP**：真实 SourceKit-LSP stdio(initialize/didOpen/publishDiagnostics)、`diagnostics` 工具、写 Swift 后自动诊断回填 AgentLoop(`[自动诊断]`)、`diagnostic` 运行事件；文档 [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md)（仅 Swift;clangd/命令型诊断与引用查找留待后续）
- **N8a ✅ 受控浏览器只读打开**：Chrome headless + CDP（Fetch 全拦截/公网校验/初始 host pin/隔离 profile/禁下载）；双开关+域名 allowlist；`browser_open` 逐动作强制审批 + taint；DOM 摘要+PNG 截图；文档 [docs/BROWSER.md](docs/BROWSER.md)
- **N8b ✅ 浏览器交互**：`browser_interact` 单次调用内多步 click/type/press/wait/scroll（声明式、最多 12 步）；审批/结果脱敏输入文本；真实 httpbin 表单提交验收；文档 [docs/BROWSER.md](docs/BROWSER.md)（跨调用持久会话/隔离下载/Mac CUA 仍未实现，后续评估）
- **N9 ✅ CLI / Headless / IDE 桥**：`hive run`（`--json`/`--jsonl`、sandbox 默认、chat 只读、full 拒绝、`--approval prompt` TTY）；`hive serve`（loopback HTTP `/health` `/v1/run` `/v1/run/stream` NDJSON；chat 只读可无 token / sandbox 强制 Bearer token；非交互审批拒绝）；复用 AgentLoop/运行台账/checkpoints/hooks；文档 [docs/HEADLESS.md](docs/HEADLESS.md)
- **N10a ✅ 成本 Governor**：内置示例价格表+`cost.prices` 覆盖、JSONL 账本、daily/monthly/total 报表；运行前预算门禁；运行中达到预算暂停(不执行待执行工具,`budget-paused`)；设置→成本面板；文档 [docs/COST_GOVERNOR.md](docs/COST_GOVERNOR.md)（自动切换模型/OTel/CI 门禁待补）
- **N10b ✅ Eval 2.0**：`rerun` 真实重跑（sandbox/chat + 模型覆盖）、pass@k/pass^k、`--models A,B` A/B、LLM judge（rubric/minScore/fail-closed）、`capture-failure` 失败→回归、`--gate-pass-rate`/`--gate-pass-power-k` CI 门禁 + `--json` + `suite-report.json`；文档 [docs/EVAL_V2.md](docs/EVAL_V2.md)（OTel/trace 导出、自动模型切换仍待补）
- **N11a ✅ 产物台账 + Handoff Capsule**：独立产物台账(版本/hash/来源/保留期/blob 恢复/清理)、设置→产物台账;DSH Handoff 兼容 Markdown + 同名同结构控制面 JSON;`hive capsule export/import/preview/list`;导入生成新 HIVE 线程;凭据脱敏;文档 [docs/ARTIFACTS_HANDOFF.md](docs/ARTIFACTS_HANDOFF.md)（DSH 侧自动发现未接线;阈值自动保存/HANDOFF 条未实现）
- **N11b ✅ 插件/技能供应链安全**：`.hive-supplychain.json`(per-file SHA-256/contentHash/权限清单/risk)、Ed25519 签名 + 本地信任库、tampered/untrusted/unsigned/unstamped 审计、隔离/恢复、设置→供应链、`hive supplychain audit|stamp|verify|trust|quarantine|restore|list-quarantine`;文档 [docs/SUPPLY_CHAIN.md](docs/SUPPLY_CHAIN.md)（安装未自动盖章、无 PKI/吊销）
- **N12a ✅ worktree 并行 Agent 团队核心**：每任务独立 worktree/分支 + sandbox Agent;并发 2–4;pause/resume/cancel;团队软预算;自动提交;合并前 review + merge-tree 冲突预检;abort/prefer 策略;`hive team run|list|review|merge`;状态持久化;文档 [docs/TEAM_WORKTREES.md](docs/TEAM_WORKTREES.md)（每 agent 独立 DB 避免 SQLite 并发冲突）
- **N12b ✅ App 团队面板 + TaskPlan 联动**：设置→团队;从未完成任务创建团队;`TeamTaskPlanSync` 状态回写/保留用户条目;暂停/恢复/取消;审查/合并菜单;每 250ms 刷新;文档 [docs/TEAM_WORKTREES.md](docs/TEAM_WORKTREES.md)
- **M2 状态：N6–N12 全部交付**;验收汇总 [docs/M2_ACCEPTANCE.md](docs/M2_ACCEPTANCE.md);后续可选增强:Mac CUA、OTel/自动模型切换、DSH 自动发现、安装自动盖章、worktree 自动清理/CI 门禁
- **UX-1 ✅ 自适应任务面板（用户反馈）**：用户反馈"任务面板不应一直显示、占顶部空间,可移到右上角/合并预览";采用Header 任务入口（checklist + done/total）→ popover 紧凑看板（336pt 宽,>2 可见任务内部滚动 208pt,隐藏已取消项,行内操作收敛更多菜单）;无任务不显示/不占顶部;`TaskPanelPolicy` 纯逻辑单测;文档 [docs/TASK_PANEL_UX.md](docs/TASK_PANEL_UX.md);原 ChatView 未使用 `planPanel` 已移除
- **UX-1 修复 ✅ 任务看板入口图标**：`checklist.badge.plus` 在系统不存在导致空白 → 改为可见的 `checklist` 图标 + 「任务」小胶囊（有任务时琥珀色高亮）；提交 `c4c98d4`
- **OBS-1 ✅ 可观测性/CI 增强**：`RunTraceExporter` OTLP JSON/JSONL（确定性 trace/span、root+事件子 span、gen_ai/tool/approval/diagnostic/cost 属性、脱敏截断）；`CostGate` + `hive cost report|gate`（max-spent/max-single-run/max-unpriced 门禁，exit 1）；`hive trace export|list`；文档 [docs/OBSERVABILITY.md](docs/OBSERVABILITY.md)（无 OTLP 推送/collector/UI viewer）
- **COST-2 ✅ 成本超限自动切换/降级**：`cost.on_budget_exceeded=pause|switch`、`fallback_model_id`；switch 时保留本轮工具、下一轮切 fallback 继续、记录「成本降级切换/降级模型继续」事件；fallback 缺失回退暂停；`AgentResult.costUSD/costPriced` 实际累计成本写入账本（主模型 billing、含切换前费用）；设置→成本新增超限动作/fallback 输入；`CostSwitchTests` 3 个；文档 [docs/COST_GOVERNOR.md](docs/COST_GOVERNOR.md)（仅单次切换/无自动切回/降级后可超原预算）

### M3「平台化」（探索，不承诺时间）

- 可选远程执行器（SSH/Docker/CI）、端到端加密同步、Web/移动只读控制面、团队策略包
- Slack/飞书/企业微信/Notion/Linear/Webhook connector；声明式 connector + automations
- 本地视觉/演示文稿/语音多模态闭环；按任务/隐私/成本路由本地与云模型
- 可视化 workflow builder 评估后再定；**不作为近期承诺**（HIVE 差异化是本地原生、可审计、可编程、长任务）

### 明确不做 / 保持差异化

- 不强制云；云端是可选执行面，本地优先不变
- 不默认开放宿主机 shell/网络；新能力一律带最小权限、审批租约、审计和可回滚
- 不执行任意 Cordis/TS 插件；维持声明式插件 + 权限清单/签名/隔离
- 不把“拖拽画布”当核心护城河；优先把 Agent 循环做可靠

## 推荐执行顺序

已完成阶段（P0/P1/P2 基础）：

```text
P0-1 持久运行台账  →  P0-2 SSRF/网关  →  P1-2 预测面板迭代 3
        ↓                    ↓
   私有评测 Lab ←—— 用 P0-1 的轨迹与失败样本
        ↓
P1-4 上下文/记忆 → P1-5 产物 → P2 Computer Use / Governor
```

下一阶段（2026-12-26 竞品差距评估后重排）：

```text
M1 可信编码闭环:
N1 工作区命令沙箱 → N2 项目规则 → N3 文件 Checkpoint → N4 Git/PR → N5 安全收尾
        ↓
M2 自动化与可观测:
N6 Hooks/Automations → N7 仓库索引/LSP → N8 受控浏览器 → N9 CLI/IDE 桥
→ N10 Eval 2.0/成本 Governor → N11 产物台账/Handoff/供应链安全
        ↓
M3 平台化:
N12 worktree 并行 Agent 团队 → 远程/团队/多模态(可选，不强制云)
```

每完成一项：更新本文件状态 / 提交记录 / README 验证计数 / 保留回滚点。

## Beta 0.1.0 发布（2026-12-26）

- **首个公开测试版 `v0.1.0-beta.1`**：Release 资产 `HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip`（+ DMG / SHA256）；版本/Info.plist/Core/CLI 统一 `0.1.0-beta.1`。
- **Beta 前真实用户验收（CUA）**：隔离 QA 环境（独立 Bundle、空 Keychain、`/tmp` 数据、本地 Ollama Flint，不调用付费 Key）真实点击/输入/重启/窗口级截图；发现并修复 12 类问题：
  - **P0 崩溃**：设置→团队存在会话时同步 git 审查触发 AttributeGraph 重入 → 异步缓存审查/Git 检测
  - **P1**：重启后 checkpoint 内部工具消息渲染为大量「正在思考…」→ `ChatReloadPresentation` 过滤 + 回归测试
  - **P1**：任务看板遮挡/默认展开/半透明/标题挤压/>2 项 popover 塌缩 → Header 入口 + popover、实底、更多菜单、固定 208pt 滚动；已复测
  - **P1**：Header 任务图标 SF Symbol 空白 → checklist + 任务/进度
  - **P1**：默认设置页模型触发 Keychain 授权阻塞 → 默认外观
  - P2 文案/视觉：成本重复标签、空状态提示、About Alpha→Beta、外观推荐值、链接品牌色
- **品牌/文档/发布**：App 图标「蜂巢之门 / The Hive Gate」（design/icon + AppIcon.icns 接入 + docs/DESIGN_ICON.md）；完整用户指南 599 行/15 章 + 内置帮助 Beta 主题；README 重构（286 行，徽章/截图/视频/架构/安全/限制/许可）；`docs/FEATURES.md`；`docs/BETA_QA_REPORT.md`；`docs/DAILY_USE_READINESS.md`；`docs/DEVELOPER_OPTIONS.md`；LICENSE GPL-3.0；Release Notes；`scripts/release_beta.sh`、`check_beta_ready.sh`；窗口级截图 8 张 + 17.7s 演示视频。
- **首次启动/本地账号/条款**：3 步引导（功能 → 可选本地账号 → 条款隐私确认）；本地账号存本机 `.hive/local-account/account.json`（仅显示名+非敏感设置，API Key 不在内）；卸载重装可恢复（配置缺失时重新触发引导并检测账号；CUA 实测）；侧栏显示账号名/默认 HIVE User（不显示系统用户名）；设置→本地账号管理；TERMS/PRIVACY 文档。
- **UI 修复**：折叠侧栏会话图标隐藏默认 Menu 箭头并对齐 40×36；开发者选项默认折叠（点击展开，记住状态）；工具设置页。
- **新工具**：`calc`/`json_query`/`datetime`/`hash_text`/`diff_text`/`regex`（默认开启、总开关+单项开关、按需暴露）；可选在线增强 `web_extract`（Jina Reader/Tavily）与 `online_search`（Tavily），默认关闭、Key 按 provider 分槽 Keychain、官方固定端点、external+审批+taint 重审；10 个新测试；`docs/TOOLS_RESEARCH.md`。
- **开发者选项**：设置分组 常用 12 项（含工具/本地账号）/ 开发者选项 7 项（默认折叠）（规则、自动化、产物台账、供应链、MCP、技能、网关）；默认设置页=外观；700pt 全部可见。
- **质量**：`408 tests in 83 suites passed`；Secret scan 当前树 + 历史通过；CUA 真实本地模型工具循环通过；未公证/未做真实付费云 E2E 等已写入 Release Notes/QA 报告。
- 详见 [docs/RELEASE_NOTES_v0.1.0-beta.1.md](docs/RELEASE_NOTES_v0.1.0-beta.1.md) · [docs/BETA_QA_REPORT.md](docs/BETA_QA_REPORT.md) · [docs/DAILY_USE_READINESS.md](docs/DAILY_USE_READINESS.md)

## 当前验收基线（Beta 0.1.0 / 第 17 轮）

- HIVE:`Build complete`;`408 tests in 83 suites passed`;`Secret scan passed`(当前树 + 历史);HIVE App running
- N1 工作区命令沙箱:`HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests` → 默认策略下临时 Swift 包 `swift test` 通过(约 7.3s,网络 denied,executed 1 test);Seatbelt 越界写/敏感读/联网拒绝与审批/台账测试通过
- 本地模型 live smoke:`HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests` → flint 经 AgentLoop 回复「本地接入成功。」(约 14s, engine=tool-loop)
- Eval CLI smoke:`1/1 passed`(真实运行 `B26FE680-...`)
- DSH Handoff:`HANDOFF_HARNESS_OK` / `HANDOFF_CONTROL_PLANE_OK` / `HANDOFF_THRESHOLD_TELEMETRY_OK` / `HANDOFF_CLIENT_HARNESS_OK`
- 最近提交:`ea68ac1`(UX-1) → `c4c98d4`(图标修复) → `17d7a84`(OBS-1) → `7e123ef`(COST-2) → 本轮(Beta 0.1.0：QA 修复/图标/文档/发布)
- **M1 + M2（N6–N12）+ UX-1/OBS-1/COST-2 已交付；首个公开测试版 v0.1.0-beta.1 发布**;验收汇总 [docs/M2_ACCEPTANCE.md](docs/M2_ACCEPTANCE.md) · Beta QA [docs/BETA_QA_REPORT.md](docs/BETA_QA_REPORT.md)（Mac CUA、DSH 自动发现、公证/自动更新等列为 Beta 后续）
