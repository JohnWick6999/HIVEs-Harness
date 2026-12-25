# 产物台账与 Handoff Capsule（N11a）

> 实现：`Sources/HiveHarnessCore/Artifacts/ArtifactLedger.swift`、`HandoffCapsule.swift`、`AgentLoop.swift`、`AppState.swift`、`Views/ArtifactLedgerView.swift`、`Sources/HiveHarnessCLI/main.swift`
> 测试：`Tests/HiveHarnessCoreTests/ArtifactHandoffTests.swift`
> 路线图：M2 / N11a（N11b 插件/技能供应链安全待续）

## 一、独立产物台账

### 数据模型 `ArtifactRecord`

- `id`, `path`(原始绝对路径), `workspaceRelativePath`, `name`, `kind`(html/pdf/image/office/text/code/other)
- `size`, `sha256`, `runID`, `threadID`, `persona`, `tool`, `source`(tool_output/manual)
- `version`(同 path 递增), `createdAt`, `expiresAt`, `blob`(=sha256)
- 索引/快照独立于 chat sessions 与 workspace 文件：清空会话/覆盖文件不丢索引

### 存储

- 目录：`~/Library/Application Support/HiveHarness/artifacts/`（CLI/headless 用 `<data-dir>/artifacts/`）
- `index.jsonl`：每行 `ArtifactRecord`（ISO8601 日期；只存元数据，不存正文）
- `blobs/<sha256>`：内容寻址快照；同内容只存一份；单文件 ≤50MB；默认保留 **30 天**
- 同 path 多次记录 → `version` 1,2,3…；`versions(of:)` 查看历史
- `prune(now:)`：删除过期记录 + 无引用 blob（保留期内记录保留）
- `restore(recordID:to:)`：从 blob 恢复到指定位置（不覆盖原路径，除非显式指定）
- `ArtifactLedger.record(fileURL:runID:threadID:persona:tool:workspace:source:)` 可手动记录

### 自动记录

- `AgentLoop` 新增可选 `artifactLedgerDirectory`；成功运行（含预算暂停前已完成工具）后从 `ToolTrace.files` / `changes` 收集文件
- App 全部 AgentLoop 入口（主对话/流式/网关/Automations 等）传 `ArtifactLedger.defaultDirectory`
- `HeadlessRunner` / `hive run` / `hive serve`（同一 AgentLoop 路径）记录到 `<data-dir>/artifacts/`
- 记录去重（同一 run 内同文件只记一次）；缺失/目录/超限文件跳过（`try?`）
- 设置 → **产物台账**：刷新、清理过期、查看版本/hash/来源/保留期、在 Finder 中显示、恢复为…（NSSavePanel）
- `AppState.refreshArtifacts()` / `pruneArtifacts()`；`recordUsage` 后刷新列表

## 二、HIVE Capsule / DSH Handoff 互通

### 格式（DSH Handoff 兼容 Markdown）

```markdown
# Task handoff capsule

- source session: <threadID>
- workspace: <path>
- generated: 2026-…Z
- visible events: N / log events: M

## Task control plane

### Goal
…
### Plan
- …
### Decisions
- …
### Artifacts
- /path/file (sha256:abc123…, v2)

## Recent task conversation

### USER
…
### ASSISTANT
…
### USER [prior handoff capsule]
…

## Recent tools invoked
- write_file
- read_file

## Continuation contract
- This is a continuation of the source session, not a new task.
…
```

- `HandoffCapsule.render()` / `parse(_:)` 兼容 DSH 的元数据、控制面、`USER [prior handoff capsule]`、工具列表、Continuation contract
- 控制面 JSON 与 DSH **同名同结构**：`{sessionId, goal, plan, decisions, artifacts, updatedAt}`，文件名 `sha256(sessionId)` 前 24 位 + `.json`
- HIVE 数据路径：`<data-dir>/handoffs/state/`；导出 md：`<data-dir>/capsules/handoff-<yyyyMMdd-HHmmss>-<8id>.md`
- **脱敏**：导出时对消息/控制面/工具做 `CapsuleRedactor`（Bearer、`sk-`、`ghp_`/`github_pat_`、api_key/access_token/secret/password 等明显凭据 → `[REDACTED]`）；限制 goal 800 字、列表 12×500、消息 900 字、整份 12000 字
- **HIVE 导出**：读取线程消息（最近 3 条 user + 5 条 assistant，按原顺序）、TaskPlan（首条 in-progress/first item → goal；items → plan）、产物台账（thread 记录 → artifacts + `sha256`/版本）、最近 run 的工具名；`goal`/`plan`/`decisions` 可用 CLI 覆盖
- **HIVE 导入**：解析 DSH/HIVE capsule → 新建 HIVE 线程，首个 user 消息 = continuation prompt（含完整 capsule + 继续指令）；写入 `sessions` 索引（HIVE App 可选中）；写入新线程的控制面状态；复制 capsule 到 `capsules/imported-…md`
- **DSH 互通范围**：
  - ✅ 格式兼容：HIVE 导出 md 可被 HIVE 重新解析；同名/同结构控制面 JSON
  - ✅ 导入 DSH capsule（`~/.dsh/handoffs/handoff-*.md`）继续 HIVE 线程
  - ✅ 可选 `--dsh-dir ~/.dsh` 将 md + state 复制到 DSH 目录（显式 opt-in，默认不写用户 DSH 目录）
  - ⚠️ 未修改 DSH 插件本身；DSH 端直接读取 HIVE 状态/自动发现 capsule 未接线（需 DSH 侧后续适配/手动使用）
- **未实现**：自动阈值保存/Handoff 操作条、compaction 前安全快照、自动切换到新线程；HIVE 侧为显式导出/导入

### CLI

```bash
# 导出
hive capsule export --workspace . --thread <threadID> --persona assistant \
  --goal "完成 N11" --plan "实现台账" --plan "实现 Capsule" \
  --decision "DSH 兼容" --artifact /path/report.md [--dsh-dir ~/.dsh] --json

# 预览/列表
hive capsule preview <capsule.md>
hive capsule list --data-dir ...

# 导入 DSH/HIVE capsule → 新 HIVE 线程
hive capsule import ~/.dsh/handoffs/handoff-xxx.md \
  --workspace . --thread my-continuation [--data-dir ...] --json
# 之后:在 HIVE App 选择该线程,或 hive run --thread my-continuation --workspace . --message "继续"
```

- 选项：`--workspace`, `--thread`, `--persona`, `--goal`, `--plan`(可重复), `--decision`(可重复), `--artifact`(可重复), `--data-dir`, `--dsh-dir`, `--json`
- `import` 默认 threadID `handoff_<sourceSession后10位>_<8uuid>`；可用 `--thread` 指定
- `CapsuleExportResult` JSON 含 path / control_state_path / dsh_path / goal / plan / artifacts / chars；导入 JSON 含 thread_id/source_session/prompt

## 验证

新增 4 个测试(`ArtifactHandoffTests`):

- 产物台账：hash/kind/版本递增/blob 写入/列表过滤/恢复旧版/缺失错误/保留期清理（0 移除 → 到期 2 记录+2 blob 删除）
- AgentLoop 集成：write_file 自动记录 note.txt（runID/thread/tool/version/workspaceRelativePath/sha/blob）
- Capsule 解析/渲染往返：元数据/控制面/`USER [prior handoff capsule]`/工具/Continuation contract；`sk-example-…` 明显假 Key 被 `[REDACTED]`；非法格式报错
- Capsule 导出/导入：HIVE 消息 + TaskPlan + 产物 → DSH 兼容 md + 同名 state JSON；`--dsh-dir` 副本；导入生成新线程（messages/session/control）；listCapsules；缺失文件报错

CLI smoke(临时 data-dir):

```text
hive run --mode chat --thread cap-thread --message "做一个报告" → exit 0
hive capsule export --thread cap-thread --goal "完成 N11 产物台账" --plan … --json
  → capsules/handoff-….md + handoffs/state/<sha24>.json; messages 2
hive capsule preview <path> → 完整控制面/对话/Continuation contract
hive capsule import <path> --thread cap-imported --json → thread messages=2, prompt 含 capsule/goal
hive capsule list → imported-…md + handoff-…md
```

全量:`374 tests in 74 suites passed`(构建/secret scan 见提交前记录)。

## 已知限制 / N11b 待续

- **N11b 未实现**：插件/技能权限清单、哈希/签名校验、隔离/回滚、供应链安全 UI（下一轮）
- 产物记录依赖工具返回的 `files/changes`；纯 shell/外部命令写出的文件不在自动台账（可手动 `record`）；目录不记录；大文件 >50MB 仅跳过
- blob 保留期默认 30 天不可在 UI 配置（代码可传 retentionDays）；无加密/完整性签名（sha256 用于完整性对照）
- Capsule 不是无损状态；不包含完整工具输出/原始日志；消息采样 3 user+5 assistant；控制面需手动策展/来自 TaskPlan；自动阈值/Handoff 条未实现
- 未写用户默认 `~/.dsh`（需 `--dsh-dir`）；DSH 侧读取 HIVE 状态/自动发现需后续插件适配
- 导入线程的 TaskPlan 不自动重建（控制面 state 保存 goal/plan/decisions/artifacts；可在会话中继续）
