# 本地 Hooks（N6a）

> 实现：`Sources/HiveHarnessCore/Agent/Hooks.swift`、`AgentLoop.swift`
> 测试：`Tests/HiveHarnessCoreTests/HookTests.swift`
> 路线图：M2 / N6a（本地 Automations 为 N6b）

## 目标

让项目在 Agent 生命周期关键点自动运行**受控**命令（例如格式化、lint、测试提醒），同时保持 HIVE 的安全边界：默认关闭、命令仍走 `.hive/policy.json` + Seatbelt + 审批、全过程写入运行台账；不执行任意 Cordis/TS 钩子代码，不依赖云。

## 开关（双重默认关闭）

1. 全局：设置 → Agent →「启用工作区 Hooks（N6）」(`AppConfig.Agent.hooksEnabled`，默认 `false`)
2. 工作区：`.hive/hooks.json` 中 `"enabled": true`

两者都为 true 才加载；缺一不执行。全局开关只能由 HIVE 配置启用，工作区文件无法自行打开它。

## 配置文件 `.hive/hooks.json`

```json
{
  "version": 1,
  "enabled": true,
  "hooks": [
    {
      "id": "format-on-write",
      "event": "file.write",
      "matcher": "Sources/**/*.swift",
      "command": "echo hook-format",
      "timeoutSeconds": 30,
      "description": "写 Swift 文件后执行格式化(示例)"
    },
    {
      "id": "after-tool",
      "event": "tool.after",
      "matcher": "write_file",
      "command": "echo hook-tool"
    }
  ]
}
```

字段：

- `id`：`[A-Za-z0-9._-]+`，≤64，唯一
- `event`：`run.start` / `run.finish` / `run.error` / `tool.after` / `file.write` / `git.commit`
- `matcher`：可选；`*` 或省略 = 全部
  - `tool.after`：tool 名（支持 `*`/`?` glob）
  - `file.write`：工作区相对路径 glob（如 `Sources/**/*.swift`）
  - `git.commit`：当前分支名 glob（如 `feature/*`）
  - `run.*`：通常省略 matcher
- `command`：单个简单命令（非空 ≤2000）；由 `run_command` 执行 → 受 N1 策略/Seatbelt 约束；不支持管道/重定向/`&&`/`;`/`$()`
- `timeoutSeconds`：1...600，可选
- `enabled`：默认 true（仍受文件/全局开关约束）
- 最多 32 条；未知事件/重复 id/非法字段 fail-closed（记录 `hook` 配置错误事件，不执行 hooks）

示例文件：[hooks.example.json](hooks.example.json)。

## 事件与触发时机

| 事件 | 触发 | subjects |
|---|---|---|
| `run.start` | runToolLoop 开始、首轮模型调用前 | 空 |
| `tool.after` | 每次工具执行结束（含失败/被拒绝） | 工具名 |
| `file.write` | 工具成功且有文件变更（`write_file`/`edit_file`/产生 `FileChange` 的工具） | 工作区相对路径列表 |
| `git.commit` | `git_workflow action=commit` 成功 | 当前分支（若有） |
| `run.finish` | 工具循环正常结束（含轮次上限总结） | 空 |
| `run.error` | invoke / streaming 失败或取消 | 空 |

- 每个匹配 hook 按配置顺序执行；一次事件只执行一次（`file.write` 多路径时只要任一匹配就执行一次）
- hook 本身通过 `RunCommandTool` 直接执行，不会再触发 `tool.after`，避免递归

## 安全与审计

- hook 命令经 N1 `RunCommandTool`：
  - `.hive/policy.json` 默认白名单（`echo` 等）自动执行；不在白名单且未 deny → 走审批
  - 默认拒绝的命令（`rm`、`curl`、`git push` 等）永远拒绝
  - Seatbelt 沙箱、默认禁网、敏感读取/越界写拒绝、超时
- 审批：`ApprovalRequest.kind=.toolExecution`，title=`hook:<id>`，审批事件 metadata 含 `hook`/`event`/`decision`
- 运行台账：每次执行写 `hook` 事件（新增 `RunEventKind.hook`，UI 图标 bolt/粉色）：
  - title `hook:<id>`；detail 含事件、命令、输出/错误；`ok` 反映命令退出码
  - metadata：`hook`、`event`、`command`
- 配置无效：写 `hook` 事件 `hooks 配置无效`（ok=false），不执行 hooks；不阻塞 Agent
- hook 输出不进入模型上下文；仅写入运行台账（模型不会自动看到 hook 输出）
- 审计/回放：运行日志「事件」页签可按时间线查看；JSON 导出包含 hook 事件

## 验证

- 配置：缺失/disabled、全局关闭、event/matcher/glob、非法字段 fail-closed
- AgentLoop：`run.start` → model → `tool.after`/`file.write` → `run.finish` 顺序与事件；`echo` hook 自动执行并记录
- 全局开关关闭：即使 `.hive/hooks.json enabled=true` 也不执行
- 审批：非白名单 hook 命令（`whoami`）触发审批，approval 事件 title=`hook:approve`；危险命令 `rm` 被策略拒绝且不产生副作用

## 已知限制 / 后续

- 不做变量插值（如 `$HIVE_FILE`）；命令是固定字符串，需要按路径处理的工具可先作用于整个仓库
- 不注入模型上下文，也不支持自定义 prompt/builtin 动作；N6b/N6 后续可加 `notify`、`prompt` 动作与运行结果回注
- hooks 同步执行，可能拉长 run 时间；受 `timeoutSeconds` 与 N1 policy 最大超时约束
- 无 shell 管道/重定向/串联（N1 策略限制）
- **N6b 尚未实现**：本地 Automations（cron 定时/文件监听/Git hook 触发器、后台执行与结果审计）
