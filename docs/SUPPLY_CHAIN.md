# 插件/技能供应链安全（N11b）

> 实现：`Sources/HiveHarnessCore/SupplyChain/SupplyChain.swift`、`Views/SupplyChainView.swift`、`AppState.swift`、`Sources/HiveHarnessCLI/main.swift`
> 测试：`Tests/HiveHarnessCoreTests/SupplyChainTests.swift`
> 路线图：M2 / N11b（N11 = N11a 产物台账/Handoff + N11b 供应链安全）

## 目标

给用户安装的**技能/插件**提供:权限清单、内容哈希、可选 Ed25519 签名与本地信任库、篡改检测、审计面板、隔离/恢复;保持 HIVE **只执行声明式 SKILL/MCP**,不执行插件 TypeScript/handler/hooks/commands。

## `.hive-supplychain.json` 盖章清单

`SupplyChainManifest`(schema `hive.supplychain/v1`):

- `id/name/version/kind(skill|plugin)/source/generatedAt`
- `files[]`:每个文件相对路径 + SHA-256 + size(跳过 `.hive-supplychain.json`、`.DS_Store`、symlink、`_versions/_proposals/_usage`;上限 500 文件)
- `contentHash`:对 `path:sha256` 排序后拼接再 SHA-256
- `permissions`:`network`, `filesystem`(none/read_only/workspace/external), `mcpServers`, `hooks`, `commands`, `skills`, `allowedDomains`, `allowedCommands`, `executesCode:false`, `autoExecute:false`, `notes`
- `risk` 计算:含 MCP/允许命令 → `high`;含 hooks/commands/network/allowedDomains → `medium`;否则 `low`
- `signature?`:`{algorithm:"ed25519", keyID, publicKey, signature, signedAt}`;签名 payload = `schema\nkind\nid\nname\nversion\ncontentHash`

### 权限推断

| 对象 | 权限 |
|---|---|
| 技能 | `filesystem=read_only`, network=false, executesCode=false, autoExecute=false;检测到 `handler.*`/`run.sh` 记 notes "HIVE 不执行" |
| 插件 | 读取 `plugin.json`:skills 数、mcpServers、hooks、commands、policy.allowed_domains/allowed_commands;MCP/允许命令 → high + network=true;hooks/commands 记 notes "HIVE 不执行";始终 executesCode=false/autoExecute=false |

> 权限清单是**声明式展示**,不是沙箱执行策略;HIVE 当前不执行插件代码/handler/hooks/commands;MCP 由 MCPRegistry 单独配置/管理,不自动启动。供应来源信息来自 `.marketplace.json` / plugin-studio。

## 签名与信任

- 本地 Ed25519 密钥:Keychain `supplychain.signing_key`(base64 32-byte raw);`SupplyChainSigner.loadOrCreate(keychain:)`
- `keyID` = `sha256(publicKey).prefix(16)`;信任库 `~/Library/Application Support/HiveHarness/supplychain/trusted_keys.json`(keyID → 公钥 base64)
- `stamp --sign`:生成签名,并默认**本地信任该签名 key**(trustSelf);其它 key 需显式 `hive supplychain trust --public-key BASE64`
- 验证:
  - 重新计算实际内容 hash 与盖章 `contentHash` 对比 → 不一致 `tampered`(列出修改/新增/缺失文件)
  - 有签名:校验 Ed25519 → 失败 `untrusted`("签名校验失败");key 不在信任库 `untrusted`("未受信任")
  - 通过且受信任 → `valid`
  - 盖章但无签名 → `unsigned`
  - 没有盖章清单 → `unstamped`(无法检测是否被修改)
- 说明:未签名盖章只证明"与盖章时一致",不证明来源;`valid` 表示"有受信任签名且内容匹配"

## 审计 / 隔离 / 回滚

- `audit(skillsDirectory:pluginsDirectory:)`:扫描用户技能目录(<id>/SKILL.md)与插件目录(plugin-studio/<id>/plugin.json);输出 `SupplyChainItem` 列表与计数(valid/unsigned/unstamped/tampered/untrusted/high-risk)
- 设置 → **供应链**:计数摘要、逐项风险/状态/权限 notes/问题、隔离按钮、隔离区列表 + 恢复
- **隔离**:把技能/插件目录移入 `supplychain/quarantine/items/<qid>-<name>`(跨卷回退 copy+remove),记录 `quarantine/records/<qid>.json`(原路径/原因/时间/kind);原目录不再被 App 加载(技能会 reload)
- **恢复**:移回原路径;原路径已存在默认拒绝;`--force` 把现有内容另移隔离后恢复;记录删除
- **技能版本回滚**:沿用 `SkillStore.versions/rollback`(`_versions/<id>/<timestamp>`;安装/覆盖前自动备份);供应链隔离与技能版本回滚互补
- 插件/技能盖章不自动在安装时发生(当前需显式 `stamp`);`audit` 会把未盖章标为 `unstamped`

## CLI

```bash
# 盖章(可选签名;--sign 用本地 Keychain key 并本地信任)
hive supplychain stamp <skill-or-plugin-dir> --kind skill|plugin \
  [--source marketplace] [--sign] [--data-dir PATH] [--keychain-service NAME] --json

# 审计(按目录扫描)
hive supplychain audit --skills <skills-dir> --plugins <plugin-studio-dir> [--strict] [--json]

# 验证单个目录(exit 0 仅当 valid)
hive supplychain verify <dir> --kind skill|plugin [--data-dir PATH] [--json]

# 信任第三方公钥
hive supplychain trust --public-key BASE64 [--data-dir PATH] [--json]

# 隔离/恢复/列表
hive supplychain quarantine <dir> [--kind skill|plugin] --reason "..." --data-dir PATH --json
hive supplychain restore <qid> [--force] --data-dir PATH --json
hive supplychain list-quarantine --data-dir PATH [--json]
```

- `audit` 退出码:0 默认(无 tampered);`--strict` 要求同时无 untrusted/unsigned/unstamped/high-risk;有 tampered 始终 exit 1
- `verify` 仅 `valid` 退出 0;其他状态 exit 1
- `--data-dir` 决定 trust/quarantine 目录;App 默认 `~/Library/Application Support/HiveHarness/supplychain`;CLI 默认 `~/Library/Application Support/HiveHarness/supplychain`
- 输出中不打印私钥;签名 Keychain account 可通过 `--keychain-service` 隔离测试

## 验证

新增 4 个测试(`SupplyChainTests`):

- 清单/权限/篡改:技能 read_only + handler notes;插件 MCP/hooks/allowedCommands → high/network,但 executesCode=false;未盖章→unstamped;盖章→unsigned;改文件→tampered 指到 SKILL.md;删 handler→"文件缺失"
- Ed25519:未信任→untrusted;信任→valid;改内容→tampered;篡改签名→untrusted("签名校验失败");错误 keyID 签名验证失败
- 审计:valid/unsigned/unstamped/tampered/high-risk 分类计数;高风险插件 id;summary
- 隔离/恢复:移出→审计不到→原路径冲突拒绝→force 另移恢复→记录清理;缺失记录报错

CLI smoke(临时目录 + 隔离 keychain service):

```text
hive supplychain stamp ... --kind skill --sign --json → signed true, key_id …, risk low
hive supplychain verify ... → valid, exit 0
hive supplychain audit --skills ... --strict → 1 item valid 1, exit 0
篡改 SKILL.md 后 verify → tampered("文件被修改或新增: SKILL.md"), exit 1
hive supplychain quarantine ... → q-xxxxxxxx; 原目录移入 quarantine
hive supplychain restore q-xxxxxxxx → 恢复原目录
```

全量:`378 tests in 75 suites passed`(构建/secret scan 见提交前记录)。

## 已知限制 / 后续

- 未自动在安装/更新时盖章;需要 `stamp`(后续可接入 MarketplaceInstaller 自动生成 sidecar + provenance 关联)
- 权限为声明式推断,未验证实际 MCP 命令;MCP 服务器由 MCPRegistry/审批另行约束;HIVE 仍不执行插件代码/handler/hooks/commands
- 信任库为本地 TOFU/手动信任;无公钥基础设施、无吊销列表、无在线签名验证;`--sign` 默认信任本地 key(适合个人/本地开发)
- 哈希覆盖常规文件(≤500),不覆盖 symlink/隐藏 `_versions`;大文件未特别限制(读入内存)
- 无自动后台监控/安装前拦截;审计通过 CLI/设置页手动触发
- 隔离仅移动目录,不删除;不阻止直接 `hive run` 读取被隔离目录外的恶意文件;App 技能 reload 后生效
- 后续 N12 worktree 并行团队
