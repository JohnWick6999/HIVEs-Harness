# 本地 Automations（N6b）

> 实现：`Sources/HiveHarnessCore/Agent/Automations.swift`、`AppState.swift`、`Views/AutomationSettingsView.swift`
> 测试：`Tests/HiveHarnessCoreTests/AutomationTests.swift`
> 路线图：M2 / N6b（N6 = N6a Hooks + N6b Automations）

## 目标

在 HIVE App 运行期间本地触发定时/文件/Git 自动化任务；不依赖云、不需要外部 cron；默认关闭、只读执行、结果写运行台账与审计文件。

## 双重开关（默认关闭）

1. 全局：设置 → 自动化 →「启用本地 Automations（N6b）」`AppConfig.Agent.automationsEnabled`，默认 `false`
2. 工作区：`.hive/automations.json` 中 `"enabled": true`

两者都为 true 才触发；全局开关只能由 HIVE 设置开启，工作区文件无法自行打开。

## 配置 `.hive/automations.json`

```json
{
  "version": 1,
  "enabled": true,
  "automations": [
    {
      "id": "daily-check",
      "name": "每日仓库自检",
      "trigger": "schedule",
      "cron": "0 9 * * 1-5",
      "prompt": "总结仓库当前状态与未提交变更,不要修改文件。"
    },
    {
      "id": "source-watch",
      "name": "源码变更检查",
      "trigger": "file",
      "path": "Sources/**/*.swift",
      "prompt": "检查最近变更的 Swift 文件是否有明显风险。"
    },
    {
      "id": "after-commit",
      "name": "提交后检查",
      "trigger": "gitHook",
      "event": "post-commit",
      "prompt": "读取最新提交 diff 并总结风险。"
    }
  ]
}
```

字段：

- `id`：`[A-Za-z0-9._-]+`，≤64，唯一；最多 16 条
- `trigger`：
  - `schedule`：5 段 cron `分 时 日 月 周`，本地时区；支持 `*`、列表、范围、步进（如 `*/15`），周 0/7 都是周日；不支持名称/宏
  - `file`：工作区相对路径 glob（`*` 不跨 `/`，`**` 任意层）；首轮建立基线，之后匹配文件有变化才触发
  - `gitHook`：仅 `event=post-commit`；通过监听 `git rev-parse HEAD` 变化实现，**不修改仓库 `.git/hooks`**；首轮建立基线
- `prompt`：非空 ≤8000 字；作为独立 automation 会话消息发送给 Agent
- `persona`：可选；默认 `config.agent.defaultPersona`
- `enabled`：默认 true；仍受文件/全局开关约束
- 非法 cron/trigger/path/重复 id → fail-closed（不执行任何 automation，UI 显示错误）

示例：[automations.example.json](automations.example.json)。

## 执行语义

- AppState 启动后在后台每 **15 秒** `tick` 一次（仅 App 运行时；关闭期间不补跑）
- 触发后顺序执行（同一时刻只有一个 automation 运行；`automationRunningID` 防重叠）
- **只读执行**：
  - 会话 thread `automation_<id>`
  - 固定 `chat` 模式 + 只读工具白名单（`read_file/list_dir/glob/grep/read_pdf/search_memory/list_skills/run_skill`）
  - 不能写文件、跑 shell、Git 变更；`approvalHandler` 拒绝；不递归 hooks；不触发技能自进化
- 结果：
  - 每次运行创建正常 RunRecord（运行日志可回放）；`runID` 关联到 lastRun
  - 更新 `~/Library/Application Support/HiveHarness/automations/state-<workspaceHash>.json`（`lastRuns`）
  - 追加 `~/Library/Application Support/HiveHarness/automations/audit.jsonl`（automationID/trigger/startedAt/durationMs/status/detail/runID）
- 手动：设置 → 自动化 →「立即运行」可随时执行（同只读策略，触发原因 `manual`）
- 当前工作区自动化配置在 App 启动/设置页加载；状态按 workspace 路径 hash 隔离

## UI（设置 → 自动化）

- 全局开关、重新扫描
- 列表：名称/触发摘要/启用状态、prompt 预览、上次运行状态/时间/耗时/触发原因/run id/detail
- 「立即运行」；错误与空状态配置示例
- 不提供在线编辑器（避免误改 JSON/注入）；直接编辑 `.hive/automations.json` 后点重新扫描

## 验证

- cron：工作日 9 点、步进、列表、周日 7、非法表达式拒绝
- 配置：三种 trigger 必填字段/重复 id/非法 path/非法 event/version
- schedule：同分钟去重、跨日触发、新 scheduler 实例从状态恢复、全局/文件关闭不触发
- file：首轮基线、跨实例持久化基线、匹配变更触发、非匹配忽略
- gitHook：非仓库不触发、基线提交不触发、新提交触发、跨实例恢复
- recordRun：lastRuns 持久化 + audit.jsonl 追加

## 已知限制 / 后续

- 仅 App 运行期间调度；无后台 daemon/launchd，不补跑错过的 cron
- 自动化固定只读；需要写操作的任务仍需主窗口/审批；不支持自定义工具或审批回调
- cron 的日与周同时限制时按 AND 匹配（非标准 cron 的 OR）；如需复杂调度请拆规则/使用明确表达式
- 文件监听为 15 秒轮询 + 内容 hash（非 FSEvents）；大目录成本受 2000 文件上限与忽略目录约束
- Git 触发器只监听 HEAD（post-commit / 切换分支）；不覆盖 post-merge/rebase/hook 脚本
- 自动化会话历史会累积在同一 thread；ContextManager 负责压缩
