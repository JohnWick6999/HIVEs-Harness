# 诊断 / SourceKit-LSP（N7b）

> 实现：`Sources/HiveHarnessCore/Agent/Diagnostics.swift`、`Tools/DiagnosticsTool.swift`、`AgentLoop.swift`
> 测试：`Tests/HiveHarnessCoreTests/DiagnosticsTests.swift`
> 路线图：M2 / N7b（N7 = N7a 仓库地图/符号索引 + N7b 诊断/LSP）

## 能力

- 本机 **SourceKit-LSP** 通过 stdio JSON-RPC 提供 Swift 类型/语义诊断（error/warning/info/hint）
- 工具 `diagnostics` 可按工作区相对路径按需诊断，或诊断最多 8 个已索引 Swift 文件
- 工具写入/修改 Swift 文件后**自动诊断并回填**：结果作为 `[自动诊断]` 消息进入下一轮模型请求，帮助模型自修复
- 诊断写入运行台账 `diagnostic` 事件（UI 图标 stethoscope/青色），含 provider/文件数/错误/警告汇总

## LSP 实现

`LSPDiagnosticsClient`（`Diagnostics.swift`）：

1. 启动 `/usr/bin/sourcekit-lsp`（stdio；不传 `--stdio`，SourceKit-LSP 默认 stdio）
2. `initialize`（rootUri=workspace、capabilities、workspaceFolders）→ 等响应
3. `initialized` → 对每个目标文件 `textDocument/didOpen`（languageId `swift`）
4. 读取 `textDocument/publishDiagnostics`；等待全部文件至少一次发布，再留 0.35s 静默窗口收集更新
5. `shutdown` + `exit` → terminate（超时 kill）
6. 服务端请求统一回 `null`，避免阻塞；stderr 丢弃；总超时 20s（工具/自动）可调

- JSON-RPC 帧：`Content-Length: N\r\n\r\n<body>`；buffer 解析 + `poll` 超时 + POSIX `read`（避免 FileHandle 在 pipe 上等待凑满长度而阻塞）
- 路径映射：URI → 工作区相对路径；只打开工作区内 `.swift` 文件
- 诊断字段：`range.start.line/character` 转 1-based `path:line:column`；severity 1/2/3/4 → error/warning/info/hint；message/source 原样保留
- 排序：path → line → column → severity；最多保留 200 条（`truncated` 标记）

## diagnostics 工具

```json
{"paths": ["Sources/HiveHarnessCore/Agent/AgentLoop.swift"]}
{}   // 省略 paths: 诊断 RepoIndex 索引到的前 8 个 Swift 文件
```

- 只读工具；加入 `WorkMode.readOnlyTools`（chat/sandbox/full 可用）；**不加入 gateway 只读白名单**（不在网关侧启动 LSP 进程）
- `ToolSelector`：问题含写入/CLI/诊断/编译/报错/typecheck/lint/diagnostic 时暴露
- 路径约束：只允许工作区内 `.swift`；越界 `permissionDenied`；非 Swift `invalidArguments`
- 返回 `report.text(maxItems: 40)`；LSP 不可用/失败时 `isError=true` 并带原因

## 自动诊断回填 AgentLoop

- 配置：`AppConfig.Agent.autoDiagnosticsEnabled`（默认 **true**；设置 → Agent 可关闭）
- 触发：工具成功且有文件变更，变更路径含 `.swift`（`write_file`/`edit_file` 等），最多取前 4 个
- 流程：
  1. `DiagnosticsService.diagnose(workspace:files:timeout:20)`
  2. 写 `diagnostic` 事件：
     - title `自动诊断` / `自动诊断(有错误)`；ok = 无错误且无服务错误
     - metadata `provider/files/errors/warnings`；detail 为诊断文本
  3. 若无服务错误且有 items：生成 `[自动诊断]` system 消息，追加到本轮 `messages`（下一轮模型可见）和 `transcript`（随最终回复落盘，后续轮次仍可见）
  4. 无问题时不回填；SourceKit-LSP 缺失/不可用（provider=`unavailable`/`none`）时**静默跳过**，不阻塞写入流程
- 回填文本含最多 12 条诊断，明确要求模型优先修复 error 或说明原因
- 关闭开关时不触发自动诊断、不产生 `diagnostic` 事件、不回填

## 验证

新增 6 个测试：

- **mock LSP**：真实子进程 Python mock；验证 JSON-RPC framing/initialize/didOpen/publishDiagnostics → 2 条映射（1-based 行列、severity/source/message、排序）；`DiagnosticsService`/`text`/`modelFeedback`
- **不可用/无 Swift**：provider `unavailable` + error；非 Swift 文件 provider `none`
- **diagnostics 工具**：输出、路径越界拒绝、非 Swift 拒绝、chat/sandbox/full 允许、gateway 不允许
- **自动回填**：AgentLoop 写 `Sources/Bad.swift` → 下一轮请求含 `[自动诊断]` + mock error；`diagnostic` 事件 errors=1/warnings=1/provider
- **自动诊断关闭**：不回填、无 `diagnostic` 事件
- **真实 SourceKit-LSP**（enabled 当 `/usr/bin/sourcekit-lsp` 可执行）：临时 `Bad.swift` → `1 errors, 0 warnings · 1 文件 · sourcekit-lsp · ~1.7s`，`Cannot convert value of type 'String' to specified type 'Int'`

全量：`343 tests in 68 suites passed`（构建、secret scan 见提交前记录）。

## 已知限制 / 后续

- **仅 Swift**；clangd/命令型诊断（`tsc --noEmit`/`pyright`/`ruff` 等）尚未接入，后续可扩展 language → server/provider 映射
- 每次调用启动独立 SourceKit-LSP（无长驻连接/缓存）；大项目首次诊断可能较慢
- 没有 quick fix / code action / diagnostics 版本跟踪；自动诊断在工具写入后同步执行，可能增加每轮耗时
- 自动回填只针对工具写入路径；用户手改/.hive 外部修改不触发（可用 `diagnostics` 工具手动查）
- 诊断最多 200 条（自动回填 12 条）；只做 error/warning 提示，不自动修改文件
