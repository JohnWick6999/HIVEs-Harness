# M2 自动化与可观测 — 验收汇总（N6–N12）

> 验收日期：2026-12-26；分支 `main`；M1（N1–N5）此前已完成。
> 本次 M2 全部 7 项（N6–N12）交付并逐项 build/test/secret scan/commit；HIVE App 运行正常。

## 交付矩阵

| 项 | 内容 | 文档 | 提交 |
|---|---|---|---|
| N6a Hooks | `.hive/hooks.json` 双开关;run.start/finish/error/tool.after/file.write/git.commit;受控命令+审批+`hook` 台账 | [HOOKS.md](HOOKS.md) | `ece65e3` |
| N6b Automations | cron/文件/Git HEAD 触发;15s 本地轮询;只读执行;state/audit;设置→自动化 | [AUTOMATIONS.md](AUTOMATIONS.md) | `8f26935` |
| N7a 仓库地图 | 增量符号索引(Swift/Python/TS/…);repo map 注入;repo_map/symbol_search;Context Bill repoMap | [REPO_INDEX.md](REPO_INDEX.md) | `753c945` |
| N7b 诊断/LSP | SourceKit-LSP stdio;diagnostics 工具;写后自动诊断回填;diagnostic 事件 | [DIAGNOSTICS.md](DIAGNOSTICS.md) | `6174b1d` |
| N8a 受控浏览器 | Chrome headless+CDP;双开关+allowlist;逐动作强制审批;Fetch 全拦截;隔离 profile/禁下载;DOM+截图 | [BROWSER.md](BROWSER.md) | `31b7fb1` |
| N8b 交互 | browser_interact click/type/press/wait/scroll;步骤校验;审批输入脱敏;真实 httpbin 表单 | [BROWSER.md](BROWSER.md) | `f0ebfbf` |
| N9 CLI/IDE 桥 | `hive run --json/--jsonl`;`hive serve` HTTP+NDJSON;chat 只读/sandbox token;full 拒绝 | [HEADLESS.md](HEADLESS.md) | `a617c88` |
| N10a 成本 Governor | 价格表+JSONL 账本+周期报表;运行前门禁;运行中暂停;设置→成本 | [COST_GOVERNOR.md](COST_GOVERNOR.md) | `a58ef2d` |
| N10b Eval 2.0 | 真实重跑/pass@k/pass^k/A/B/LLM judge/失败→回归/CI 门禁 | [EVAL_V2.md](EVAL_V2.md) | `d877b11` |
| N11a 产物台账/Handoff | ArtifactLedger(版本/hash/blob/保留期/恢复);DSH 兼容 Capsule 导出/导入;`hive capsule` | [ARTIFACTS_HANDOFF.md](ARTIFACTS_HANDOFF.md) | `c306640` |
| N11b 供应链安全 | `.hive-supplychain.json` 权限/哈希;Ed25519 签名+信任库;篡改审计;隔离/恢复;`hive supplychain` | [SUPPLY_CHAIN.md](SUPPLY_CHAIN.md) | `b005416` |
| N12a worktree 团队 | 独立 worktree/分支;并发 2–4;暂停/恢复/取消;软预算;自动提交;合并审查/冲突策略;`hive team` | [TEAM_WORKTREES.md](TEAM_WORKTREES.md) | `c6613d3` |
| N12b 团队面板 | 设置→团队;用预测任务面板创建;TeamTaskPlanSync 回写;暂停/恢复/取消;审查/合并;250ms 刷新 | [TEAM_WORKTREES.md](TEAM_WORKTREES.md) | 本轮 |

## 最终验证

- `./scripts/build.sh` → Build complete
- `./scripts/test.sh` → **383 tests in 76 suites passed**
- `./scripts/check_secrets.sh` + `--history` → Secret scan passed
- `./scripts/make_app.sh` + 启动 → HIVE App running
- 关键 live/真实验收(历史轮次已执行，非 mock):
  - N1:`HIVE_SANDBOX_LIVE=1` 临时 Swift 包 `swift test` 在 Seatbelt 下 exit 0、网络 denied(~7.2s)
  - N5:`HIVE_PINNED_HTTP_LIVE=1` 默认 HTTPGetTool 固定 IP → example.com HTTP 200
  - N7b: 真实 SourceKit-LSP → 1 error(`Cannot convert value of type 'String' to specified type 'Int'`)
  - N8: 真实 Chrome(`HIVE_BROWSER_LIVE=1`,9/9): example.com DOM+PNG;httpbin 表单 type/click/submit → `/post`
  - N9 CLI smoke:hive run JSON/JSONL;serve health/run;full 拒绝;sandbox 无 token 拒绝
  - N10b CLI smoke:capture→replay→rerun 2 trials→suite-report;gate exit 0
  - N11a CLI smoke:capsule export/preview/import/list
  - N11b CLI smoke:stamp --sign→verify valid→audit strict→tamper exit1→quarantine→restore
  - N12a CLI smoke:team run 2 tasks completed→review→list→merge noChanges;Core 测试覆盖自动提交/冲突/覆盖合并
- 全量测试中实时外部依赖(SourceKit-LSP)随测试运行;浏览器 live/本地模型 live 由环境变量控制(默认跳过)。

## 安全基线回顾（N5 之后持续保持）

- N1 工作区命令:策略白名单 + Seatbelt + 默认禁网 + 审批/审计
- N5 网关 Token Keychain;http_get DNS pinning;taint 强制新鲜审批
- N6 Hooks/Automations:默认关闭、受控命令、只读自动化、审计
- N8 浏览器:allowlist + 逐动作审批 + CDP Fetch 全拦截 + 隔离 profile + 禁下载
- N9 Headless:不提供 full;chat 只读/sandbox 受控;serve sandbox 强制 Bearer token;非交互审批拒绝
- N10 成本:运行前预算、运行中暂停;价格为估算(可覆盖)
- N11b 供应链:Ed25519 本地信任;无签名为 unsigned;仍不执行插件代码/handler/hooks/commands

## 已知遗留 / 后续增强（不阻塞 M2 交付）

1. **Mac CUA**:N8 浏览器已完成;本机 App 控制未实现(审批/审计边界已设计,后续独立项)
2. **OTel/trace 导出、CI 成本门禁、自动模型切换/降级**:N10 中成本 pause/重启/门禁已有;自动切换与 OTel 未做
3. **DSH Handoff 自动发现**:格式/状态已兼容、HIVE 可导入 DSH capsule;DSH 侧读取 HIVE 状态/自动发现未接线;阈值自动保存/Handoff 操作条未做
4. **供应链**:安装/更新未自动盖章;无 PKI/吊销/在线签名验证;本地 TOFU 信任
5. **团队**:要求当前工作区是 Git 仓库;团队面板从既有未完成任务创建(不自动建计划条目);合并后不自动跑测试/CI;worktree 不自动清理;App 重启后运行中团队不自动恢复
6. **Eval**:真实 rerun/A-B 需用户模型/预算;smoke 未调用付费模型;无并行 trial
7. **浏览器**:无跨调用持久会话;下载全禁;DNS rebinding 对重定向/子资源仅校验时解析+拦截(初始 host 已 pin)
8. **Automations**:仅 App 运行时 15s 轮询;不补跑错过的 cron;Git 仅 HEAD post-commit

## 后续 UX 跟进（用户反馈，2026-12-26）

- **UX-1 自适应任务面板**：无任务/全部完成空闲时隐藏；有任务仅header 任务入口，不占顶部；点击展开紧凑悬浮卡片（336pt，宽高有上限，>2 项内部滚动）；header 快速添加任务；`TaskPanelPolicyTests` 3 个；详见 [TASK_PANEL_UX.md](TASK_PANEL_UX.md)。

## 后续 UX / OBS 跟进（2026-12-26）

- **UX-1** 自适应任务面板（`ea68ac1`）；**入口图标修复**（`c4c98d4`：`checklist.badge.plus` 不存在 → `checklist` + 任务）
- **OBS-1** 可观测性/CI：trace OTLP/JSONL 导出 + 成本门禁；详见 [OBSERVABILITY.md](OBSERVABILITY.md)（`17d7a84`）
- **COST-2** 成本超限自动切换/降级：`on_budget_exceeded=switch` + `fallback_model_id`；实际累计成本记入账本；设置→成本；详见 [COST_GOVERNOR.md](COST_GOVERNOR.md)

## 复核入口

- 代码:`Sources/HiveHarnessCore/{Agent,Browser,CLI,Cost,Eval,Artifacts,SupplyChain,Team,...}`、`Sources/HiveHarnessCLI`、`Sources/HiveHarnessEval`
- 测试:`Tests/HiveHarnessCoreTests/`(76 suites,383 tests)
- 文档索引:README「功能一览」与各 docs/*.md
- 运行:`swift build` → `.build/debug/hive` / `HiveHarnessEval`;`./scripts/make_app.sh` → `build/HiveHarness.app`
