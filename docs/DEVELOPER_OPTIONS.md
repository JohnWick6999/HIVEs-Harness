# 开发者选项与隔离测试环境

> 目标：日常用户打开设置只看到「常用」；高级/开发者能力集中到「开发者选项」，不干扰普通使用。
> Beta 0.1.0 起生效；详细用户操作见 [USER_GUIDE.md](USER_GUIDE.md) §8/§9。

## 设置分组

| 分组 | 页面 |
|---|---|
| **常用**（12 项） | 外观、模型、Agent、**工具**、人格、**本地账号**、成本、团队、产物、记忆、帮助、关于 |
| **开发者选项**（7 项；**默认折叠**，点击标题展开） | 规则、自动化、产物台账、供应链、MCP、技能、网关 |

- 侧栏按分组显示；默认选中「外观」（不再一开设置就读 Keychain Key）。
- 全部 19 个页面功能保持不变；分组仅影响导航层级与视觉优先级；开发者选项默认折叠（`settings.developerExpanded` AppStorage 记住展开状态）。
- 组内页面的风险/高级说明沿用各页原有文案；高风险能力仍默认关闭并受审批/策略约束。

## QA/隔离运行环境变量

仅用于开发、测试、演示与自动化；普通使用无需设置。

| 变量 | 作用 | 默认 |
|---|---|---|
| `HIVE_DATA_DIR` | 覆盖 Application Support 数据目录（DB、config、costs、checkpoints、artifacts、teams、evals、capsules） | `~/Library/Application Support/HiveHarness` |
| `HIVE_WORKSPACE` | 覆盖默认工作区 | `~/Documents/HiveHarness` |
| `HIVE_KEYCHAIN_SERVICE` | 覆盖 Keychain service（用隔离 service，避免读取真实 Key） | `com.hiveharness.app` |

实现：`Sources/HiveHarnessCore/Config/HiveRuntimeEnvironment.swift`；App 在 `AppState.init` 读取，Cost/Checkpoint/Artifact/Team/Handoff/Eval 的 `defaultDirectory` 也统一走 `resolveDataDirectory()`。

### QA 启动示例（Beta QA 使用过）

```bash
mkdir -p /tmp/hive-qa/data /tmp/hive-qa/workspace
# 在 workspace 放一个 Git 仓库;config.json 可只配 Ollama 本地模型
open -n --env HIVE_DATA_DIR=/tmp/hive-qa/data \
  --env HIVE_WORKSPACE=/tmp/hive-qa/workspace \
  --env HIVE_KEYCHAIN_SERVICE=com.hiveharness.qa \
  build/HiveHarness.app
```

- 隔离后不会读取/写入真实 Keychain、真实会话 DB 或工作区。
- 首次用真实 Keychain 仍由 macOS 弹窗授权（用户决定）；不要在 Issue/日志/截图粘贴 Key。
- Beta QA 实测详见 [BETA_QA_REPORT.md](BETA_QA_REPORT.md)。

## CLI 开发相关速查

```bash
./scripts/build.sh                 # debug build
./scripts/test.sh                  # 全量测试（Swift Testing）
./scripts/check_secrets.sh         # 当前树密钥扫描
./scripts/check_secrets.sh --history
./scripts/make_app.sh [release|debug]
./scripts/release_beta.sh          # 发布构建+打包+校验（需 gh 登录用于上传）
./scripts/check_beta_ready.sh      # 发布前自动检查（文档/素材/图标/密钥/链接/归档）
hive trace export --run <id>       # OBS-1: OTLP/JSONL
hive cost report|gate             # OBS-1: 成本报表/CI 门禁
hive team run|review|merge        # N12: worktree 团队
```

## 发布/QA 注意事项

- 发布包必须仅含 `.app`；不得打包 `agent.db/config.json/teams/cost ledger` 或任何用户工作区/Key。
- 截图/视频使用窗口级捕获（`screencapture -l`），QA 数据隔离且无真实 Key。
- `docs/assets/screenshots` 与 `docs/assets/media` 中的截图/视频均来自隔离 QA 环境；成本页包含 3 条 QA 演示 fixture 以展示按模型/未定价 UI（详见 BETA_QA_REPORT）。
