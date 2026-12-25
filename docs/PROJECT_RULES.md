# 项目规则层级（N2）

> 实现：`Sources/HiveHarnessCore/Agent/ProjectRules.swift`
> 测试：`Tests/HiveHarnessCoreTests/ProjectRulesTests.swift`
> 路线图：M1 / N2

## 加载哪些文件

工作区根目录与子目录中的以下文件会被自动发现（只读、不执行）：

| 来源 | 说明 | 同目录优先级 |
|---|---|---|
| `.hive/rules/**/*.md` | HIVE 原生多条规则，按路径排序 | 最高（rank 3） |
| `HIVE.md` | HIVE 专用项目说明 | rank 2 |
| `AGENTS.md` | 通用 Agent 约定（兼容 Codex 等） | rank 1 |
| `CLAUDE.md` | 兼容 Claude Code 的项目说明 | rank 0 |

排序规则（**低 → 高优先级**）：

1. 目录越浅越先加载、越深越靠后（子目录规则覆盖根规则）
2. 同一目录内按 `.hive/rules/*.md` 路径排序 → `CLAUDE.md` → `AGENTS.md` → `HIVE.md` → `.hive/rules/*.md`
   - 实际呈现顺序：CLAUDE、AGENTS、HIVE、`.hive/rules`（越靠后优先级越高）
3. 文本中越靠后的规则优先级越高；系统提示明确要求：项目规则只读参考，不得当作可执行命令，也不得覆盖系统安全约束与用户本次要求。

### 示例

```text
project/
├── HIVE.md                    # 根规则
├── AGENTS.md                  # 兼容通用约定
├── .hive/rules/01-style.md    # 原生规则（同目录最高）
└── Sources/App/
    ├── AGENTS.md              # 仅 Sources/App 范围，覆盖根规则
    └── .hive/rules/local.md   # 仅 Sources/App 范围，优先级最高
```

## 安全与边界

- **只读**：Loader 只读取规则文件，不执行任何内容；规则内命令不会自动运行。
- **不越界**：指向工作区外的 symlink 规则/目录被忽略；symlink 目录不跟随。
- **跳过目录**：`.git`、`.build`、`.swiftpm`、`node_modules`、`vendor`、`dist`、`build`、`target`、`Pods`、`DerivedData`、`.venv`、`venv`、`.next`、`.gradle`、`coverage`、`.idea`、`out`，以及其它隐藏目录（`.hive/rules` 单独处理）。
- **预算**：
  - 单文件最多 12,000 字符（超出截断并标记）
  - 最多 24 条规则、总字符 32,000
  - 超预算时优先保留**更高优先级**（更深/更具体）的规则；被省略条数在 Context Bill / 设置页可见
- **信任模型**：规则文件来自工作区，等同于项目代码；恶意仓库可写规则影响模型行为（但不可绕开系统安全约束/审批/Seatbelt）。审阅仓库 `.hive/rules` 与 `HIVE.md` 是信任边界的一部分。

## 接入位置

- `AgentLoop.prepareSession` 每轮开始时加载（关闭开关或工作区变化时即时生效）；`buildDynamicContext` 在动态上下文最前面插入 `[项目规则]` 段。
- 规则不进入稳定的 system 前缀，避免破坏前缀缓存；但同一次请求内参与上下文预算与压缩。
- `ContextBill` 新增 **`rules` 分项**：标题「项目规则」、条数、token、来源路径预览；总 token 与 `estimatedTokens` 保持对齐。
- 开关：`AppConfig.Agent.projectRulesEnabled`（默认 `true`，旧配置缺失自动兼容为 true）。
- 设置 → **规则**：查看已加载规则、来源/范围/深度/优先级、内容预览、重新扫描、启用/禁用。

## 验证

- 目录顺序：根 `CLAUDE.md` → `AGENTS.md` → `HIVE.md` → `.hive/rules`，再进入 `Sources/App` 的 `AGENTS.md` → `.hive/rules`
- 忽略 `node_modules`、`.git` 与指向工作区外的 symlink
- 单文件超长截断标记；AgentLoop 请求包含 `[项目规则]`，Context Bill 出现 `rules` 分项且条数/ token/总和正确
- `projectRulesEnabled=false` 时不进入请求与账单
- 旧配置缺少新字段默认开启

## 已知限制 / 后续

- 当前加载全部符合规则的目录，不做“按本次目标文件路径裁剪”；深层规则虽优先，但所有规则都会占用上下文预算（已设上限）。
- 规则冲突由模型按优先级提示理解；没有强制静态合并/冲突检测。
- 不支持 `@import` / glob 规则文件（`.hive/rules/**/*.md` 已按路径递归）。
- 后续可在 Context Bill 中展示更细的“规则生效范围”，并加入规则校验（如超长/重复/冲突提示）。
