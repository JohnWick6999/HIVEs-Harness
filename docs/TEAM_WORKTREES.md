# worktree 并行 Agent 团队（N12a + N12b）

> 实现：`Sources/HiveHarnessCore/Team/TeamCoordinator.swift`、`Sources/HiveHarnessCLI/main.swift`、`HeadlessRunner`/`GitWorkflowService`
> 测试：`Tests/HiveHarnessCoreTests/TeamTests.swift`
> 路线图：M2 / N12（N12a 核心 + N12b App 团队面板/TaskPlan 联动）

## 能力

- 一个 `TeamSession` 含 1–8 个任务;每个任务一个**独立 git worktree + 分支**，由独立 sandbox Agent 执行
- 并发上限 2...4（配置夹取到 2...4；CLI 允许 1...4，推荐 2...4）
- `pause` / `resume` / `cancel`：暂停只阻止新任务启动，运行中的任务让其完成；取消会取消排队任务并尽力取消运行中任务
- 团队**软预算** `budgetUSD`：启动新任务前检查已花费（按模型价格表估算）；达到后剩余 queued → `skippedBudget`，不自动打断正在运行的任务
- 每个 agent 成功后**自动提交** worktree 中的改动（`team: <title>`）；不自动合并/推送
- 状态持久化 `~/Library/Application Support/HiveHarness/teams/<teamID>.json`（CLI `--data-dir` 下 `teams/`）
- `TeamMergeService`：只读**合并前审查**（改动文件、ahead commits、`git merge-tree` 冲突预检）；显式合并（默认冲突 abort / 可选 preferBranch / preferBase）
- 生产 executor 复用 `HeadlessRunner` → `AgentLoop`：每 agent 在自身 worktree 以 **sandbox** 模式运行；`approvalHandler=nil` → approval-gated 工具一律拒绝；不自动切换分支/合并/推送

## 模型

### `TeamSession`

- `id`, `workspace`, `baseBranch`, `createdAt/updatedAt`, `maxConcurrency`(2...4)
- `budgetUSD?`, `spentUSD`, `status` (`prepared/running/paused/completed/failed/cancelled/budgetExhausted`), `paused`, `budgetExhausted`
- `tasks: [TeamTask]`

### `TeamTask`

- `id`, `title`, `prompt`, `status` (`queued/running/completed/failed/cancelled/skippedBudget`)
- `agentID` (`agent-1`…), `branch` (`hive/<teamSuffix>/agent-N`), `worktreePath` (`.hive/worktrees/<teamSuffix>/agent-N`)
- `runID?`, `commitHash?`, `resultSummary?`, `error?`, `costUSD?`, `startedAt?`, `finishedAt?`

> `agentID` 在团队内唯一;`branch` 以团队 id 后缀隔离;每个 task 的 worktree 路径创建前必须不存在。

## 流程

1. `TeamCoordinator.prepare(workspace:tasks:maxConcurrency:budgetUSD:baseBranch:teamID:)`：
   - 校验 Git 仓库、当前/指定 base 分支;创建 worktree/分支（复用 `GitWorkflowService.addWorktree`）
   - 失败时清理本次已创建的 worktree
   - 写入 `teams/<teamID>.json`;任务全部 `queued`
2. `TeamCoordinator.run(teamID:executor:)`：
   - 并发调度（`withTaskGroup`;最多 maxConcurrency 个 in-flight）
   - `autoCommit`：任务完成后在 worktree 中 `git add` + `git commit "team: <title>"`;无改动则记录当前 HEAD
   - 每个任务完成后估算成本（`CostGovernor.costUSD`，使用团队 `CostSettings` 价格表；未知模型 $0）并累计 `spentUSD`
   - 预算达到 → 剩余 queued 标 `skippedBudget`
   - 状态:全部 completed/skippedBudget → completed;有 failed → failed;预算耗尽 → budgetExhausted;pause 中 → paused;cancel → cancelled
3. 审查/合并：`TeamMergeService.review(team:)` → `[TeamMergeReview]`;`merge(team:taskID:strategy:)` → `TeamMergeResult`

### 生产执行器

`TeamCoordinator.makeProductionExecutor(dataDirectory:keychainService:persona:modelOverride:)`:

- 每个任务 `HeadlessRunner(workspace: task.worktreePath, mode: .sandbox, dataDirectory: <data>/team-runs/<task.id>, configURL: <data>/config.json, approvalHandler: nil, keychain: KeychainStore(service:), modelOverride:)`
- **独立 DB 目录**避免并行 AgentLoop 并发写同一 `agent.db`（修复 `StorageError` 并发冲突）；模型配置仍读共享 `config.json`/Keychain
- 消息含 `[团队任务 agent-N]` 与 worktree/branch 约束（只改本 worktree,不切换/合并/推送）
- 没有审批回调：外部写入/full-only 工具拒绝;`run_command` 仍按 `.hive/policy.json` + Seatbelt
- 成本账本/产物台账在各自 `team-runs/<task.id>` 下;团队总花费由协调器按结果估算

## App 团队面板 + TaskPlan 联动（N12b）

设置 → **团队**:

- **用当前任务计划创建团队**:取当前会话预测任务面板中未完成项(最多 4 个);任务标题 = 计划条目内容
  - 目标:可选输入;默认当前会话最近一条用户消息(≤500 字)
  - 并发 2/3/4;软预算 USD 可选;要求当前工作区是 Git 仓库且无运行中的团队/会话 run
  - 每个任务 prompt:`团队目标… 子任务: <item> …`;创建 worktree/分支(TeamCoordinator.prepare)后后台运行
- **TaskPlan 回写**:`TeamTaskPlanSync.apply(session,to:&plan)`(Core,测试覆盖)按任务标题匹配计划条目:
  - `queued/failed/skippedBudget → pending`;`running → inProgress`;`completed → completed`;`cancelled → cancelled`
  - 只改匹配条目;其它条目/用户内容不变;`origin=.user` 保留;同步 `plan.running`(running/prepared/paused 为 true)与 `plan.runID=teamID`
  - App 每 250ms 轮询 `coordinator.session`,更新 `teamSessions` 并 `store.updateTaskPlan` 写回(revision++);当前会话的 `taskPlan` 立即刷新
  - 预测任务面板与团队面板显示同一任务状态;用户手动编辑的未匹配任务不会被覆盖
- **团队面板**:按会话列出 tasks / status / branch / commit / cost / 摘要 / 错误;实时显示 review(ahead commits、files、冲突文件)
  - 按钮:暂停 / 恢复 / 取消(仅针对本 App 进程内启动的团队;`teamRunningIDs`);完成后审查、`合并` 菜单(默认 / 分支优先 / base 优先)
  - 合并结果/冲突提示写入 `teamMessage`;刷新团队会话
- 仅当工作区为 Git 仓库才可创建;UI 会提示;任务/工位持久化在 `teams/`;刷新后可看到 CLI/历史团队(只读/审查;暂停恢复仅活动团队)
- 团队执行仍复用 `TeamCoordinator.makeProductionExecutor`(每 agent sandbox + 独立 DB);创建团队不占用当前会话 `isBusy`,但会阻止同时启动第二个团队(按钮禁用)
- 测试:新增 `TeamTests.taskPlanSync`(状态映射、用户 origin/未匹配条目保留、running/runID、幂等、完成态)

## 暂停/恢复/取消（Core API）

```swift
let coordinator = TeamCoordinator(dataDirectory: dataDir)
let session = try await coordinator.prepare(workspace: repo, tasks: [...], maxConcurrency: 2)
let runTask = Task { await coordinator.run(teamID: session.id, executor: executor) }
await coordinator.pause(teamID: session.id)   // 不再启动 queued;运行中完成
await coordinator.resume(teamID: session.id)  // 继续 queued
await coordinator.cancel(teamID: session.id)  // 排队取消;running 尽力取消
let final = await runTask.value
```

- 测试验证:并发上限=2;pause 后 queued 不启动;resume 后完成;cancel 后第 3 个任务不启动
- CLI `team run` 是一次性进程;跨进程 pause/resume 需 App/嵌入 API 调用 `TeamCoordinator`（N12b 面板将接入）

## 合并审查与冲突

`TeamMergeService(workspace:)`（只操作 base 工作区;不自动 push）:

- `review(team:)`:对 completed 任务分支:
  - `changedFiles = git diff --name-only base...branch`
  - `aheadCommits = git rev-list --count base..branch`
  - `conflicts = git merge-tree --write-tree --name-only base branch`（exit 1 → 冲突文件）
  - 只读;不改工作区/分支
- `merge(team:taskID:strategy:)`:
  - 要求当前在 `baseBranch` 且**已跟踪改动干净**（untracked 不阻止,如 `.hive/worktrees`）
  - 无新提交 → `noChanges`
  - strategy `.abort`（默认）:若 merge-tree 预检冲突 → `conflict`（不改工作区）;否则 `git merge --no-ff -m "Merge team task <agentID>: <title>" <branch>`
  - 合并冲突 → `git merge --abort` 清理后返回 `conflict` + 冲突文件
  - `.preferBranch`（`-X theirs`）/`.preferBase`（`-X ours`）:用户显式选择覆盖冲突;不自动
  - 失败返回 `failed`
- 冲突解决建议:在 worktree/分支中修复冲突并提交后重试;或显式选择 prefer 策略;abort 保证 base 工作区恢复
- 审查/合并仅在测试与 CLI 中验证;App 面板尚未接入(N12b)

## CLI

```bash
# 运行(one-shot):每个 --task "Title: prompt" 一个 worktree/agent
hive team run --workspace <git-repo> \
  --task "后端: 实现 API" --task "前端: 实现页面" \
  --concurrency 2 [--budget 5] [--model MODEL] \
  [--data-dir PATH] [--keychain-service NAME] --json

hive team list [--data-dir PATH] [--json]
hive team review <team-id> [--data-dir PATH] [--json]
hive team merge <team-id> <task-id> [--strategy abort|prefer-branch|prefer-base] [--data-dir PATH] [--json]
```

- `run --json` 输出 session + `summary/completedCount/failedCount/queuedCount/runningCount/skippedCount`;exit 0 仅当 `status=completed && failedCount=0`
- `review` 只读;`merge` exit 0 当 merged/noChanges,conflict/failed exit 1
- `list --json` → `{"sessions":[...]}`（含 computed 字段）
- `data-dir` 默认 `~/Library/Application Support/HiveHarness`;团队文件 `teams/`;每 agent 运行数据 `team-runs/<task-id>/`
- 运行后 worktree/分支保留供审查/合并;清理:审查/合并后 `git worktree remove` + 删分支（未自动清理）

## 验证

新增 4 个测试(`TeamTests`):

- prepare + 并行执行:4 任务、独立 worktree/分支、并发上限 2（maxActive==2）、自动提交后 worktree 干净、commit/cost 记录、状态持久化、review 4 个 ahead≥1 无冲突
- 暂停/恢复/取消:并发 2 启动 2 个后 pause → queued 不启动;resume → 完成;cancel → 第 3 个不启动且 status cancelled
- 软预算:4 任务、并发 2、budget 0.5、每任务成本 1.0 → 2 completed + 2 skippedBudget、spent=2.0、budgetExhausted、未启动 skipped 无 startedAt
- 合并审查/冲突:两分支改同文件;先审后合并 task1 → merged;task2 冲突 → abort 返回 conflictFiles ["shared.txt"] 且工作区干净;preferBranch → merged 覆盖;未知任务 failed

CLI smoke(临时 repo + 隔离 keychain,本地回退无真实模型调用):

```text
hive team run --workspace /tmp/repo --task "A: ..." --task "B: ..." --concurrency 2 --json
  → status completed, completedCount 2, two worktrees/branches, commitHash HEAD
hive team review <team> → 2 reviews (ahead 0/files empty 因本地回退无改动)
hive team list --json → 1 session, summary
hive team merge <team> <task> → noChanges, exit 0
```

(本地回退不产生改动,所以 ahead=0;真实模型可产出文件改动,由 Core 测试验证自动提交/合并/冲突路径。)

全量:`382 tests in 76 suites passed`(构建/secret scan 见提交前记录)。

## 已知限制 / 后续

- App 团队面板要求当前工作区是 Git 仓库;CLI/历史团队在 UI 中可查看/审查,但 pause/resume 仅本进程启动的活动团队;CLI one-shot 不支持跨进程 pause/resume
- 团队任务从预测任务面板创建时取**未完成项**;不会自动为团队任务新建 TaskPlan 条目(需先有计划);提示词/并发/预算创建后不可在 UI 修改
- 面板每 250ms 轮询磁盘状态(非事件推送);关闭 App 后运行中团队不会自动恢复(worktree/状态保留);需重新创建或手工处理
- 合并后不自动运行测试/CI;不自动清理 worktree/分支;不自动 push/PR
- 团队总成本仅为按价格表估算的 `spentUSD`;每 agent 独立 DB/成本账本,未与 App 成本报表聚合
- 预算为软上限:只在启动新任务前检查;并发中的任务可超出;不自动降级/切换模型
- 任务独立 worktree 均从同一 base 创建;完成后需按序审查合并;后续分支之间可能冲突;冲突解决目前是 abort/prefer 策略或手工,无自动三方合并
- worktree 创建失败回滚/自动提交失败只记录(commitHash 可能为 nil);worktree 不自动清理;不自动 push/PR
- 无合并后测试/CI 门禁集成;无团队级成本账本聚合(只有 spentUSD 估算)
- 生产 executor 每个 agent 独立 DB;团队跨 agent 不共享长期会话(独立 thread)
