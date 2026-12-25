# 成本 Governor（N10a）

> 实现：`Sources/HiveHarnessCore/Cost/CostGovernor.swift`、`AgentLoop.swift`、`AppState.swift`、`Views/CostSettingsView.swift`
> 测试：`Tests/HiveHarnessCoreTests/CostGovernorTests.swift`
> 路线图：M2 / N10a（N10b Eval 2.0 待续）

## 能力

- 本地**价格表 + JSONL 成本账本 + 周期报表 + 预算门禁**
- 默认关闭预算保护（`AppConfig.CostSettings.enabled=false`）；关闭时不记账、不限制；启用后由 `AgentLoop` 统一记账并在超限时暂停
- 覆盖所有走 AgentLoop 的运行：App 主对话、CLI/headless、`hive serve`、App 内网关、Automations
- 设置 → **成本**：开关、周期/预算、当前周期报表、按模型汇总、最近记录
- 不联网、不对接账单 API；按 token 用量与价格表**估算**

## 配置

`config.json`:

```json
{
  "cost": {
    "enabled": true,
    "budget_usd": 5.0,
    "period": "daily",
    "prices": {
      "my-model-id": {
        "input_per_million": 1.00,
        "output_per_million": 4.00,
        "cached_input_per_million": 0.20
      }
    }
  }
}
```

- `enabled` 默认 `false`；`budget_usd` 默认 `0`（不设上限，但仍记账）；`period` = `daily` / `monthly` / `total`（默认 daily）
- `prices`：按模型 id **子串**覆盖内置示例价格（不区分大小写；最长匹配优先）；`cached_input_per_million` 缺省沿用输入价
- 旧配置缺失 `cost` → 默认关闭/无上限（不破坏既有配置）

### 内置示例价格（USD / 百万 token）

| 模型 id 子串 | 输入 | 输出 | 缓存输入 |
|---|---:|---:|---:|
| deepseek-chat | 0.27 | 1.10 | 0.07 |
| deepseek-reasoner | 0.55 | 2.19 | 0.14 |
| gpt-4o-mini | 0.15 | 0.60 | 0.075 |
| gpt-4o | 2.50 | 10.00 | 1.25 |
| claude-sonnet-4 | 3.00 | 15.00 | 0.30 |
| claude-3-5-haiku | 0.80 | 4.00 | 0.08 |
| ollama / local-fallback | 0 | 0 | 0 |

> ⚠️ 以上为示例估算（编写时参考值），可能随官方调价过期；请按实际账单在 `cost.prices` 覆盖。未知模型按 $0 并在报表/账本 `priced=false` 标记。

## 成本计算

```
costUSD = (uncachedPrompt × inputPerMillion
         + cachedPrompt × (cachedInputPerMillion ?? inputPerMillion)
         + completion × outputPerMillion) / 1,000,000
```

- 使用 `LLMUsage` 的 prompt/completion/cached tokens；AgentLoop 每轮模型调用用 `callUsage` 累计本轮估算
- 本地回退/ollama 价格为 0；实际费用以供应商账单为准

## 预算门禁（AgentLoop 内执行）

1. **运行前**：`remainingBudgetForNewRun` 读取当前周期账本；若 `spent >= budget` → 抛 `CostGovernorError.budgetExceeded`，不调用模型，不产生新运行费用（App 显示错误；CLI 退出码 1）
2. **运行中**：每轮模型调用后累计 `runCostUSD`；若 `runCostUSD >= remaining` 且本轮模型还请求了工具 → **暂停**：
   - 不执行本轮待执行的工具（避免未验证副作用）
   - 返回 `engine="budget-paused"` 的回复，说明已用/预算金额与未执行工具数量
   - 已发生的模型费用仍记账（无法撤销）；不会自动切换模型（切换/降级尚未实现，仅暂停）
   - 运行事件新增 `cost` 类型：`成本预算` / `模型成本` / `成本预算暂停`
3. 本轮最后一次模型调用若是直接最终回复（无工具调用），费用可能略超预算；下一次运行会被前置门禁拒绝
4. 记账在成功/预算暂停运行落盘后写一条 `CostRecord`（`runID/threadID/persona/model/engine/tokens/costUSD/priced/recordedAt`）；失败运行不计费（已消耗的真实 token 可能未记录，属保守估算缺口）
5. `cost.enabled=false`：不校验、不记账、不产生 cost 事件（既有行为不变）

## 账本与报表

- 路径：`~/Library/Application Support/HiveHarness/costs/ledger.jsonl`（App/默认 AgentLoop）；`hive run/serve --data-dir X` 使用 `X/costs/ledger.jsonl`
- 每行一个 `CostRecord` JSON；追加写入；损坏行跳过；无自动轮转（后续可加）
- 周期区间：daily `[本地日 00:00, 次日 00:00)`；monthly `[本月 1 日, 下月 1 日)`；total 全量；按 `recordedAt` 过滤
- `CostReport`：`period/since/generatedAt/budgetEnabled/budgetUSD/spentUSD/remainingUSD/runCount/pricedRunCount/unpricedRunCount/tokens/byModel[]/recent[]`
- 设置→成本显示：周期摘要/预算进度、按模型汇总、最近 15 条、未定价提示、账本路径

## 验证

新增 6 个测试：

- 价格表：内置、子串最长匹配、自定义覆盖、缓存价、未知模型/本地模型
- 账本/周期报表：daily 不含次日、monthly/total 汇总、按模型、未定价、超预算/剩余
- 运行前门禁：已用尽 → `CostGovernorError`、模型零调用
- 运行中暂停：首轮 toolCall 且费用超预算 → 第二轮不调用、工具不执行、`budget-paused`、`cost` 事件、账本记录
- 未设上限：正常完成并记账；关闭：不记账/不限制
- 旧配置默认值

全量：`363 tests in 72 suites passed`（构建/secret scan 见提交前记录）。

## 已知限制 / N10b 待续

- **未实现自动切换/降级模型**：超限只暂停；如需继续，用户调高预算或切换周期/模型后重试
- 价格表是估算，未对接账单/供应商余额；失败/取消运行的真实 token 未记账；并发运行各自按开始时余额判断可能小幅超出
- 缓存 token 使用 `cachedTokens`；不同供应商缓存计费口径可能不同
- 账本无轮转/导出命令（UI 可看最近记录；文件为 JSONL 可自行分析）
- 无 OTel/trace 导出与 CI 成本门禁（Roadmap 原 N10 项，后续实现）
- **N10b 待续**：真实模型重跑/A-B、pass^k、LLM judge、失败→回归 case、EvalLab 2.0 报告
