# Git / PR 工作流（N4）

> 实现：`Sources/HiveHarnessCore/Workbench/GitWorkflowService.swift`、`Tools/GitWorkflowTool.swift`
> 测试：`Tests/HiveHarnessCoreTests/GitWorkflowTests.swift`
> UI：工作台 → 变更 → Git 操作；路线图 M1 / N4

## 能力

- 只读（**无需审批**）：`status`、`diff`（含 staged）、`branches`、`review`
  - `review` 输出当前分支、工作区变更、未暂存/已暂存 `diff --stat`、提交前检查提示
- 本地变更（**需审批**）：`branch`（创建/切换）、`stage`（全部或指定相对路径）、`commit`（message）、`worktree`
- 远端/PR（**始终需明确审批**）：`push`（非强制）、`pr`（通过本机 `gh` 创建）
- **从不 force push、不自动推送、不自动 commit**
- 提供 `git_workflow` 工具（模型可调用）与工作台 Git 操作面板（用户可点击）

## 工具调用

```json
{"action":"status"}
{"action":"review"}
{"action":"branch","name":"feature/n4"}
{"action":"stage","paths":["Sources/Foo.swift"]}
{"action":"commit","message":"feat: ..."}
{"action":"push","remote":"origin","branch":"feature/n4"}
{"action":"pr","title":"...","body":"...","base":"main","head":"feature/n4"}
{"action":"worktree","name":"feature/wt"}
```

- `stage` 省略 `paths` = `git add -A`
- `pr` 省略 `base` 自动检测 `origin/HEAD` → `main`/`master` → 当前分支；省略 `head` 用当前分支
- `worktree` 默认路径 `.hive/worktrees/<branch 中 / 换成 ->`
- 参数校验：分支名走 `git check-ref-format --branch`、拒绝前导 `-`；remote 只允许 `[A-Za-z0-9._-]+`；路径必须相对且不含 `..` / 绝对路径；PR base≠head、title 非空 ≤500、body ≤30000

## 审批与审计

- `WorkMode.sandbox` / `full` 允许 `git_workflow`；`chat` / gateway 只读白名单不允许
- 工具内部使用 `ApprovalHandler`：
  - subject：`git_workflow:branch:<repo>:<name>`、`git_workflow:stage:<repo>`、`git_workflow:commit:<repo>`、`git_workflow:push:<repo>:<remote>:<branch>`、`git_workflow:pr:<repo>:<head>:<base>`、`git_workflow:worktree:<repo>:<name>`
  - `kind=.toolExecution`；10 分钟审批租约按 subject 复用
- AgentLoop 的审计包装把每次工具级审批写入 run 的 `approval` 事件（title=`git_workflow`，metadata `decision`/`subject`）
- 工具结果写入 `tool` 事件；commit 结果含 short hash/branch/message，PR 输出 URL，push 输出 remote/branch
- 未配置审批处理器时：只读可用；所有变更/远端动作直接拒绝

## UI（工作台 → 变更）

- 保留 `git status --short + git diff` 展示；下方新增 Git 操作面板：
  - 分支名 →「创建/切换分支」
  - 提交信息 →「暂存全部并提交」
  - 「推送当前分支」→ 确认对话框（说明非强制）→ 执行
  - PR 标题/描述 →「创建 PR」→ 确认对话框（说明不自动 push、依赖 gh 登录）→ 执行
- 操作输出/错误内联显示；完成后刷新 diff

## PR 前提与限制

- `pr` 使用本机 `gh`（优先 `/opt/homebrew/bin/gh`）；需要 `gh auth login`
- `pr` **不会自动 push**；需先推送 head 分支（且远端存在）
- `gh` 不存在/未登录时返回可操作错误；可通过环境 `PATH`/`GH_TOKEN` 支持 CI
- 未实现：merge/auto-merge、PR review comments/approve、CI 状态轮询、强制推送、跨仓库 PR
- `review` 是确定性 diff/stat 摘要，不是 LLM 代码评审；真正的语义 review 可由 Agent 使用 read/grep/diff 继续分析
- Git 命令由宿主进程执行（不是 Seatbelt 内），因此所有写操作/远端操作强制审批；只读命令不审批

## 验证

- 真实临时仓库：branch/status/stage/commit/review 闭环；非法分支/remote/越界路径/空 commit 拒绝
- 本地 bare remote：push 后校验远端 `refs/heads/feature/push`
- mock `gh`：校验 `pr create --base/--head/--title/--body` 参数与 URL 解析；缺 gh 报错
- worktree 创建在 `.hive/worktrees/...` 且分支存在
- 工具：只读不审批；变更/推送/PR 走审批（拒绝/缺失 handler 不执行）；PR 输出 URL
- AgentLoop：两个 git_workflow 调用产生两条 `approval` 事件，真实 git log 验证提交消息
