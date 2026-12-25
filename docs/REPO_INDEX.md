# 仓库地图与符号索引（N7a）

> 实现：`Sources/HiveHarnessCore/Agent/RepoIndex.swift`、`Tools/RepoIndexTools.swift`
> 测试：`Tests/HiveHarnessCoreTests/RepoIndexTests.swift`
> 路线图：M2 / N7a（N7b 诊断/LSP 适配待续）

## 能力

- 增量扫描工作区源码，提取文件摘要与符号定义（类型/函数）
- 生成有界 **repo map** 注入 Agent 动态上下文，并新增 Context Bill「仓库地图」分项
- 只读工具 `repo_map` / `symbol_search`（chat/sandbox/full 可用；gateway 只读白名单也可用）
- 不引第三方依赖、不联网、不改文件

## 支持语言与提取规则

| 语言 | 扩展名 | 提取（启发式） |
|---|---|---|
| Swift | `.swift` | class/struct/enum/protocol/actor/extension、func、typealias |
| Python | `.py` | class、def/async def |
| TypeScript/JS | `.ts/.tsx/.js/.jsx/.mjs/.cjs` | class/interface/enum/type、function、`const x = (...)` |
| Go | `.go` | func(含接收者)、type |
| Rust | `.rs` | struct/enum/trait/impl、fn |
| Java/Kotlin/C# | `.java/.kt/.kts/.cs` | class/interface/enum/record/object/struct、部分方法 |
| Ruby/PHP/C/C++ | `.rb/.php/.c/.h/.cpp/.cc/.cxx/.hpp` | class/module/def、class/interface/trait/enum/function 等 |
| Shell | `.sh/.bash` | 仅文件统计（不提取符号） |

- 启发式正则 + 行号，不是完整 AST/LSP 语义；误报/漏报可能（注释行跳过，字符串内声明不保证）
- 每文件最多 80 个符号；单个匹配只取一个符号
- 符号 kind 尽量取真实类型（class/struct/enum/protocol/actor/extension/interface/...）；不支持的归为 type/func

## 扫描边界

- 跳过隐藏文件/目录、`.git`、`.build`、`.swiftpm`、`node_modules`、`vendor`、`dist`、`build`、`target`、`Pods`、`DerivedData`、`.venv`、`venv`、`.next`、`.gradle`、`coverage`、`.idea`、`out`
- 不跟随 symlink；只索引工作区真实路径内文件
- 文件：≤512,000 字节、UTF-8、非二进制（含 NUL 跳过）；最多 3,000 文件、深度 ≤12
- 超限时 `truncated=true`，地图会提示/按预算截断

## 增量缓存

- `RepoIndexService.shared` 进程内按 workspace 路径 + 文件 SHA-256 缓存（符号/行数/语言）
- 同一运行周期内未变文件完全复用；只重新解析 hash 变化的文件；删除文件自然从缓存丢弃
- 缓存不落盘（App 重启后首次重建）；不按数量淘汰，避免多工作区并发时挤掉当前 workspace 缓存
- `parsedFileCount` / `reusedFileCount` 暴露在快照中，供测试/审计

## Repo Map 与上下文预算

- 动态上下文 `[仓库地图]`：`renderMap(maxChars: 4000, maxSymbols: 60)`
  - 标题/文件数/符号数/语言统计
  - 主要目录（按文件数，最多 8 个，两级路径聚合）
  - 关键符号（类型优先，按路径/行号；`- path:line kind name`）
  - 超出字符/符号预算时停止并提示用 `repo_map`/`symbol_search`
- 空工作区/无源码文件 → 不注入该段（不影响既有上下文）
- Context Bill 新增 `repoMap` 分项：标题「仓库地图」、文件数、token、预览；与 `estimatedTokens` 总和保持对齐

## 工具

```json
{"action": "repo_map"}                          // 实际参数: {}；默认 8000 字符 / 120 符号
{"query": "AgentLoop"}                          // symbol_search
{"query": "Sources/", "kind": "type", "limit": 30}
```

- `repo_map`：返回有界地图；空工作区返回说明
- `symbol_search`：名称/路径子串（大小写不敏感）匹配；`kind=type` 匹配类型类；结果按名称前缀优先排序；最多 100 条
- 只读：加入 `WorkMode.readOnlyTools`、`gatewayReadOnlyTools`、`ToolSelector.core`

## 验证

- Swift/Python/TS 符号提取（class/struct/enum/extension/func/interface）与行号
- 忽略 node_modules/.hidden/越界 symlink；注释行不提取
- 增量：第二次 `parsed=0,reused=2`；修改一文件 `parsed=1,reused=1` 并更新符号
- `repo_map`/`symbol_search` 工具；空 query 拒绝；未找到提示；只读模式放行
- AgentLoop 请求包含 `[仓库地图]`；Context Bill `repoMap` 分项 count/tokens/总和正确
- 全量 `./scripts/test.sh` → 337 tests / 67 suites

## 已知限制 / N7b 待续

- **诊断/LSP**：N7b 已接入 SourceKit-LSP（Swift）、`diagnostics` 工具与写后自动回填，见 [DIAGNOSTICS.md](DIAGNOSTICS.md)；clangd/命令型诊断与引用查找仍待后续
- 符号索引是启发式，不支持引用查找/调用图/精确作用域；后续可接 LSP workspace symbol/references
- 仓库地图为文件/符号摘要，不是语义搜索/向量索引
- 无持久化磁盘缓存；超大仓库首次索引耗时；符号选择是简单优先级，不是 pagerank
