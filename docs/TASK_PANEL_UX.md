# UX-1 自适应任务面板（用户反馈，2026-12-26）

> 反馈：任务面板不应该一直显示；应随对话/Agent 任务出现；占据顶部空间过多；可移到右上角或合并到预览。
> 实现：`Sources/HiveHarnessCore/Agent/TaskPanelPolicy.swift`、`Views/TaskForecastPanel.swift`、`Views/ChatView.swift`
> 测试：`Tests/HiveHarnessCoreTests/TaskPanelPolicyTests.swift`
> 规划位置：ROADMAP「UX-1」；不影响 N6–N12 的 TaskPlan/团队联动语义。

## 采用方案

**右上角悬浮小胶囊 + 点击展开紧凑卡片**（而非合并进预览），并新增顶部「添加任务」小按钮。

- 不再把 TaskForecastPanel 放在 header 下方占一整行/顶部空间;改为消息区右上角 overlay
- 没有任务/全部完成或取消且空闲时**完全隐藏**
- 有任务时默认只显示一个小胶囊（进度 + 当前焦点 + 展开箭头）;点击才展开卡片
- 展开卡片固定窄宽（336pt）、任务多时内部滚动（>2 个任务最大高度 208pt）;不挤占正文布局，浮在右上角
- 头部紧凑化:去掉常驻的「本轮/下一轮/后续」「rev」「执行中可编辑」文字（保留 help / 图标提示）;保留冲突提示、批量菜单、添加/收起

## 显示策略（可测试）

`TaskPanelPolicy`:

- `shouldShow(items:isBusy:)`:
  - 无任务 → `false`（即使 `isBusy`）
  - 有 `pending` / `inProgress` → `true`
  - 全部 `completed` / `cancelled` → 仅 `isBusy` 时 `true`（运行中 agent 可能继续写回计划）;空闲 → `false`
- `collapsedByDefault = true`：任务出现时先以胶囊出现,不主动展开
- `maxWidth = 336`、`maxBodyHeight = 208`、`scrollThreshold = 2`
  - 1–2 个任务:卡片高度随内容,不出现滚动框
  - 3+ 个任务:列表 `ScrollView` 限制 `maxHeight=208`
- `focusItem(items:)`:胶囊上显示 `inProgress`，否则首个 `pending`;无则只显示进度
- 视图隐藏时自动重置 `expanded=false`（`onChange(of: shouldShow)`），下次出现仍是胶囊

## 布局变化（ChatView）

- 顶部 `VStack` 中删除 `TaskForecastPanel()` 那一行（不再占 header 下方空间）
- 在消息区 `ZStack` 上加 `.overlay(alignment: .topTrailing)`:
  - `TaskForecastPanel().padding(.top, 10).padding(.trailing, 16).zIndex(20)`
  - 展开卡片浮在消息右上角,不推挤消息/输入框
- 「回到最新对话」按钮仍在消息区右上;当胶囊可见时下移（`.padding(.top, showsTaskPill ? 56 : 12)`）避免与胶囊重叠
- 删除原 ChatView 中未使用的旧 `planPanel`/`planExpanded`/状态图标 helpers,避免与新版重复
- 团队面板/TaskPlan 联动不变:团队任务状态仍回写 TaskPlan,胶囊/卡片展示同一 `state.taskPlan`

## 手动添加任务（面板隐藏时仍可预建计划）

- Header 右侧新增「checklist 图标 + 任务」小胶囊按钮（不占空间;始终可用）。修复:`checklist.badge.plus` 在当前系统不存在导致入口空白,改用系统可用的 `checklist` 并显示「任务」文字（`showsTaskPill` 时高亮琥珀色）
- 点击弹出 popover:任务内容 + 预计轮次（本轮/下一轮/后续）+ 添加
- 添加后 `state.addTaskPlanItem(...)` → 右上角胶囊出现（默认收起）;可点击展开编辑
- Agent `todowrite` 仍自动驱动任务计划;用户也可在展开卡片里原样编辑/加轮次/改状态/优先级/删除/归档

## 保留的既有能力

- 行内编辑内容、状态菜单、优先级、轮次、上下移动、删除
- 全部完成/全部取消、归档展开、revision 冲突「保留我的/采用最新」、错误刷新
- 任务计划/团队面板/TaskPlanSync 数据层不变;`TaskPlan` JSON 兼容

## 验证

新增 3 个测试(`TaskPanelPolicyTests`):

- 可见性:空/全完成/全取消空闲 → 隐藏;pending/inProgress/混合 → 显示;全完成但 busy → 显示
- 尺寸:默认收起;≤2 任务不滚动;3+ 滚动且高度=208;宽度≤360、高度≤240
- 焦点:优先 inProgress,其次首个 pending;无活跃返回 nil

全量:`386 tests in 77 suites passed`。

UI 构建:`./scripts/build.sh` + `./scripts/make_app.sh` 通过;App 启动运行。SwiftUI 视图本身无自动 UI 测试,布局需在 App 中目视复核（胶囊/展开/快速添加）。

## 已知限制 / 后续

- 胶囊/卡片位置固定右上角,暂不可拖拽;展开卡片会覆盖消息右上局部（用户可收起,不占布局）
- 去掉了常驻 rev/轮次统计文本(数据仍在 help/团队面板/存储中);若需要可做 tooltip
- 快速添加 popover 的轮次提供 1/2/3;其它轮次仍可在展开卡片中修改
- 未截图/录屏存证;仅代码构建 + 策略单测 + App 运行
- 后续可评估把胶囊 merge 到「预览」菜单（本次选择更直接的右上角悬浮方案）
