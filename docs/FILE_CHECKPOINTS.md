# 文件级 Checkpoint / Rewind（N3）

> 实现：`Sources/HiveHarnessCore/Tools/WorkspaceCheckpoint.swift`
> 测试：`Tests/HiveHarnessCoreTests/WorkspaceCheckpointTests.swift`
> UI：运行日志 →「文件」页签；路线图 M1 / N3

## 为什么

运行台账能回放“发生了什么”，但 `write_file`/`edit_file`/`shell`/`run_command` 对工作区的真实修改没有文件级可逆性。N3 为每一轮 run 建立独立于 Git 的工作区文本快照，支持审查 diff 与恢复，默认拒绝覆盖用户在本轮之后的修改。

## 工作方式

```text
run 开始(工具执行前) ── 扫描工作区文本文件 ── 内容寻址 blob(before manifest)
        ↓ 工具/命令执行(write/edit/shell/run_command…)
run 结束 ── 再次扫描 ── 比较 hash ── added / modified / deleted 条目 ── 保存 checkpoint
```

- 每个 checkpoint 绑定 **RunRecord.id**（`runID`），同时记录 threadID/persona/workspacePath
- 存储位置：`~/Library/Application Support/HiveHarness/checkpoints/`
  - `manifests/<runID>.json`：本轮变更清单、前后 hash/size、manifest 文件数、是否截断
  - `blobs/<sha256>`：按内容寻址的前后文件文本，自动去重
- 快照在 `AgentLoop.runToolLoop` 开始时创建；离开时（成功/失败/取消）尽量 finalize；**非 Git 工作区可用**
- 自动覆盖 `write_file`、`edit_file`、`run_command`、`shell` 等所有对文本文件的修改（不依赖工具返回 FileChange）

## 捕获范围与限制

- **只捕获文本文件（UTF-8）**，单文件 ≤ 1,000,000 字节；二进制/Office 文档/图片不纳入
- 最多 3,000 个文件；总字符 ≤ 8,000,000；深度 ≤ 12
- 跳过隐藏文件/目录、`.git`、`.build`、`.swiftpm`、`node_modules`、`vendor`、`dist`、`build`、`target`、`Pods`、`DerivedData`、`.venv`、`venv`、`.next`、`.gradle`、`coverage`、`.idea`、`out`
- 不跟随 symlink（文件/目录）；工作区外路径不进入快照
- 超出数量/大小/二进制限制时 `truncated=true`；UI 会提示且禁用“恢复整轮”，可逐文件审查
- 应用被强杀时可能来不及 finalize（无 checkpoint；已落盘工具轨迹仍在运行台账）
- 恢复不会回写运行台账/事件；它只恢复工作区文件
- 本轮之后用户再编辑同一文件 → 默认冲突拒绝（见下）

## 恢复语义与安全

- **单文件恢复**：`WorkspaceCheckpointStore.restoreFile(runID:relativePath:force:)`
  - `added` 文件 → 删除
  - `modified` → 写回 before 内容
  - `deleted` → 重新创建 before 内容
- **整轮恢复**：`restoreTurn(runID:force:)`
  - 先对所有条目做**预检**（路径安全 + 当前 hash + blob 完整性），任何冲突/缺失都**不写任何文件**
  - 通过后统一恢复
- **不覆盖用户未提交改动**：
  - before 快照就是“本轮开始前”的状态（包含用户此前未提交的改动）；普通恢复会回到那个状态
  - 如果文件在本轮结束后又被用户修改，当前 hash ≠ checkpoint 的 `afterHash` → 默认抛 `restoreConflict` 并列出文件；可显式 `force` 覆盖
  - 路径必须相对、无 `..`；父目录真实路径必须在工作区内，防 symlink 逃逸
- **UI**：运行日志选中 run →「文件 N」页签
  - 每个 entry 显示 added/modified/deleted、+/- 行数、前 40 行行级 diff
  - 「恢复此文件」「恢复整轮」；确认对话框提供普通恢复与「强制恢复(覆盖之后修改)」
  - 冲突错误内联展示；截断快照禁用整轮恢复

## 保留与 GC

- `WorkspaceCheckpointStore(retentionLimit:)` / `AppConfig.Agent.checkpointRetentionLimit`（默认 100 轮）
- 每次 finalize 后自动 `prune()`：保留最近 N 个 manifest，删除旧 manifest 以及不再被任何保留 manifest 引用的 blob
- 可手动 `prune(keeping:)`；测试覆盖旧 run 删除与 blob GC

## 验证

- 一轮内 modified/deleted/added 三类均正确，before/after 内容可读回
- 单文件恢复冲突保护；force；added 删除 / deleted 重建
- 整轮恢复预检：有冲突时任何文件都不写；force 全量恢复
- 非 Git 工作区、忽略构建/依赖/隐藏文件、工作区外 symlink 忽略
- retention=2：旧 manifest 与无引用 blob 清理
- AgentLoop 自动为真实 run 创建 checkpoint；用 `RunRecord.id` 恢复新增文件

## 后续

- 二进制/Office 文件快照（可单独用文件 hash + 备份）
- Checkpoint 列表/清理 UI（当前仅按 run 查看；GC 自动）
- 与 N4 Git/PR 联动：恢复前/提交前 diff 审查、按 worktree 隔离
- 大仓库性能：增量 snapshot/缓存；当前每轮全量扫描文本（已设上限）
