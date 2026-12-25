# UX-1 自适应任务面板（用户反馈，2026-12-26；含 Beta 前 CUA 修复）

> 反馈：任务面板不应该一直显示；应随对话/Agent 任务出现；不要占顶部空间；可移到右上角或合并预览；入口要有可见图标。
> 实现：`Sources/HiveHarnessCore/Agent/TaskPanelPolicy.swift`、`Views/TaskForecastPanel.swift`、`Views/ChatView.swift`
> 测试：`Tests/HiveHarnessCoreTests/TaskPanelPolicyTests.swift` + CUA 真实窗口验收（见 [BETA_QA_REPORT.md](BETA_QA_REPORT.md)）

## 最终形态：Header 任务入口 → popover 看板

Beta 前实测后定为更干净的方案（取代最初的消息区右上角悬浮胶囊）：

1. **Header 右侧「任务」入口**（`checklist` 图标，系统可用 SF Symbol）：
   - 没有待办/进行中任务：显示 `checklist + 任务`，点击打开看板/添加任务
   - 有任务：显示 `checklist + done/total`（琥珀色高亮），点击打开 popover 看板
   - 入口不占顶部整行、不遮挡消息；**没有任务时看板本身完全不出现**
2. **点击入口 → header popover 任务看板**：
   - 固定窄宽 336pt；1–2 个可见任务自适应高度，>2 个内部滚动，最大列表高度 208pt
   - 实底卡片（跟随深浅色 windowBackground，不再半透明透出正文）
   - 默认收起；下次打开 popover 查看；不再自动展开占屏
   - 看板内保留：添加任务、行内编辑、状态/优先级/轮次/上移下移/删除
   - 缺省 `collapsedByDefault=true` 表示看板默认不铺开（header 入口始终可见）
3. **关闭 popover**：点击外部/Esc 关闭；不推挤聊天内容/输入框
4. 原 ChatView 未使用 `planPanel` 已移除

## 任务显示规则

`TaskPanelPolicy`（纯逻辑，单测）：

- `visibleItems(items)`：隐藏 `cancelled` 项目；被取消任务仍保留在存储，不占卡片空间、不计入进度分母
- `shouldShow(items:isBusy:)`：
  - 无任务/只有已取消 → 隐藏
  - 有 `pending` / `inProgress` → 显示
  - 全部 `completed` → 仅 `isBusy` 时保留（运行中 agent 可能继续写回）；空闲时隐藏
- `focusItem`：优先 `inProgress`，否则首个 `pending`
- `maxWidth=336`、`maxBodyHeight=208`、`scrollThreshold=2`
- 进度：`完成数 / 可见（非取消）任务数`；看板只展示可见任务

## 行内布局（Beta 前 CUA 发现并修复）

旧行把 状态/标题/优先级/上移/下移/轮次/编辑/删除 全塞进 336pt，导致任务标题被压成逐字换行；且卡片半透明透出正文。修复：

- 行内只保留：`状态菜单` + `标题(最多2行，完整宽度)` + `优先级` + `编辑铅笔` + `更多 … 菜单`
- 「更多」菜单：状态、优先级、预计轮次、上移/下移、删除任务（低频操作收敛）
- 元信息：用户 origin 小图标、进行中/高优先级小标签；不再挤占标题
- 卡片实底 + 阴影，正文不透明；行背景 subtle
- 移除因 `collapsedByDefault` 语义用反导致的「默认展开」bug（现在看板由 header 按钮打开）

## 手动添加任务

- 打开 header「任务」popover → 底部「+ 添加任务」→ 输入内容 → 选择轮次（本轮/下一轮/后续/…）→ 回车/添加
- 也可从 header 入口无任务时直接添加
- 添加后关闭 popover，header 入口变为 `0/1`；再点击可查看/编辑
- 已取消任务通过「更多 → 状态」或旧数据保留；可在更多菜单恢复为待办或删除；删除后若没有可见任务看板/计数隐藏

## 保留的既有能力

- 行内编辑内容、状态、优先级、轮次、上下移动、删除
- 全部完成/全部取消、归档展开、revision 冲突「保留我的/采用最新」、错误刷新
- `origin=user` 任务保护、Agent `todowrite` 自动更新、`expectedRevision` 冲突合并不变
- TaskPlan 与团队面板联动（`TeamTaskPlanSync`）不变；任务看板展示同一 `state.taskPlan`

## 验证

- `TaskPanelPolicyTests`：可见性、可见任务（取消不参与）、尺寸/滚动阈值、焦点选择
- **CUA 真实 App 测试**（隔离 QA 数据 + 本地 Ollama，无真实 Key）：
  - 旧问题复现：展开卡片默认展开、半透明、行挤压 → 修复后重新构建验证
  - 修复后：header `checklist 0/1` 入口可见；打开 popover 显示紧凑任务行、实底、标题正常换行；无消息遮挡
  - 通过真实键盘输入/回车在 popover 添加任务；QA `task_plans` revision 增长
  - 设置页从默认「外观」进入，不再一开设置就触发 Keychain 读取；QA 隔离 keychain 无提示
- 完整流程记录：[BETA_QA_REPORT.md](BETA_QA_REPORT.md)

## 已知限制 / 后续

- 看板是 header popover，无法同时并排查看长任务；一次显示内容有限（最多 208pt 滚动）
- 没有拖拽排序/跨轮拖拽；上移/下移在更多菜单中
- 弹出位置跟随 header 按钮（右上角）；窗口过小时可能覆盖部分消息（用户可点击外部关闭）
- 未做自动 UI 测试/截图回归；CUA 实测 + 策略单测为准
- 后续可评估把看板并入「预览」侧栏/独立任务中心、键盘快捷键、任务耗时/成本聚合
