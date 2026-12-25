# 可观测性与 CI 增强（OBS-1）

> 实现：`Sources/HiveHarnessCore/Observability/RunTraceExporter.swift`、`Sources/HiveHarnessCore/Cost/CostGate.swift`、`Sources/HiveHarnessCLI/main.swift`
> 测试：`Tests/HiveHarnessCoreTests/ObservabilityTests.swift`
> 路线图：后续增强 / OBS-1（N10 遗留的 OTel/trace 导出与 CI 成本门禁）

## 一、Trace 导出（OTLP JSON / JSONL）

复用现有 RunRecord + 成本账本，纯离线生成、**不联网发送**（写出文件后由用户/CI 发送到自己的 collector）。

### `hive trace export|list`

```bash
# 查看运行
hive trace list [--persona assistant] [--limit 20] [--data-dir PATH] [--json]

# 导出单次运行:OTLP JSON(默认)
hive trace export --run <RUN_ID> --out trace.json [--data-dir PATH] --json

# 导出为 JSONL(便于 grep/jq)
hive trace export --run <RUN_ID> --format jsonl --out trace.jsonl

# 按线程取最新运行(需 --thread + --persona,默认 assistant)
hive trace export --thread <THREAD_ID> --persona assistant --out trace.json
```

- `--out` 可选:省略则原始 trace 输出到 stdout
- `--json` 配合 `--out`:输出导出元数据 `{type:"trace_export", run_id, trace_id, format, out, chars, spans}`;不污染 trace 文件
- 查找运行:`--run` 优先;否则 `--thread` 取最新;找不到 exit 1
- 默认 `--data-dir ~/Library/Application Support/HiveHarness`;DB `agent.db`;成本账本 `costs/ledger.jsonl`
- **不自动发送**;无 OTLP endpoint/认证;后续可接 collector

### OTLP JSON 结构

`resourceSpans[0].resource.attributes`: `service.name=hiveharness`, `service.version`, `telemetry.sdk.name=hiveharness`, `telemetry.sdk.language=swift`, `hive.export.schema=obs-1/otlp-json`

`scopeSpans[0].scope.name=hiveharness.trace`; spans:

- **根 span** `hive.run <model>`:
  - 确定性 `traceId`=sha256("hive.trace:"+runID) 前 32 hex;`spanId`=sha256("hive.span:"+runID+":root") 前 16 hex;无 parent
  - 属性:`hive.run.id`, `hive.run.status`, `hive.thread.id`, `hive.persona`, `hive.model`, `gen_ai.response.model`, `gen_ai.usage.input_tokens`, `gen_ai.usage.output_tokens`, `hive.tokens.total`, `hive.event.count`, `hive.reply.preview`
  - 有成本记录时:`hive.cost.usd`(double), `hive.cost.priced`(bool), `hive.cost.prompt_tokens/completion_tokens/cached_tokens`
  - status:completed → code 1(OK),其它(failed/running)→ code 2(ERROR)
- **子 span**(每个非 started/finished 事件;parent=根 spanId;spanId 由 runID+event.seq 确定性派生):
  - `.model` → `gen_ai.chat <model>`;`gen_ai.operation.name=chat`, `gen_ai.request.model`, `hive.round`
  - `.tool` → `hive.tool <name>`;`hive.tool.name`, `hive.tool.ok`
  - `.approval` → `hive.approval <name>`;`hive.approval.decision`, `hive.approval.ok`
  - `.hook`/`.diagnostic`/`.cost`/`.error`/`.context`/`.plan`/`.question`/`.answer` → `hive.<kind> <title>`;事件 metadata 均写入 `hive.metadata.<key>`;diagnostic errors/warnings、cost run_cost_usd 额外映射
  - `hive.event.kind/title/seq/detail`, timestamps 来自事件时间与 durationMs;`event.ok=false` 或 `.error` → status 2
- 所有字符串属性经 `CapsuleRedactor` 脱敏(Bearer、`sk-`、`ghp_`、`github_pat_`、api_key/secret/password 等明显凭据 → `[REDACTED]`),detail 截断 2000 字符;不导出完整 prompt/tool arguments(仅事件 detail/replyPreview)
- **`started`/`finished` 不生成子 span**(根 span 已覆盖);JSONL 保留全部事件

### JSONL 结构

- 第一行:`{type:"run", schema:"obs-1/jsonl", run_id, trace_id, span_id, thread_id, persona, status, model, started_at, finished_at?, prompt_tokens, completion_tokens, reply_preview, cost_usd?, cost_priced?}`
- 后续每事件一行:`{type:"event", run_id, seq, kind, title, detail, timestamp, ok?, duration_ms?, metadata?}`;detail/metadata 脱敏+截断(metadata 500)
- 行数 = 1 + run.events.count;空行末尾常规换行

## 二、成本 CI 门禁（CostGate）

`CostGate.evaluate(records:periodRecords, policy:)` 纯逻辑;CLI `hive cost report|gate`:

```bash
# 周期报表(配置的 cost.period;可 --period 覆盖)
hive cost report [--period daily|monthly|total] [--data-dir PATH] [--json]

# CI 门禁:任一指定阈值不通过 → exit 1
hive cost gate --period daily --max-spent-usd 5 --max-single-run-usd 1 --max-unpriced 0 [--json]
```

- 阈值(全部可选,至少一个):
  - `--max-spent-usd`:周期内总花费 ≤ 阈值
  - `--max-single-run-usd`:周期内单次运行最高花费 ≤ 阈值
  - `--max-unpriced`:未定价运行数 ≤ 阈值(提醒在 `cost.prices` 补价格)
- `CostGateResult`: `{passed, failures[], checkedRuns, spentUSD, maxSingleRunUSD, unpricedRuns}`;`--json` 输出
- 边界:等于阈值通过;空记录且无最低运行数要求时通过;比较容忍 1e-7 误差
- 周期来自 `CostGovernor.periodRecords(now:)`(daily/monthly/total 与本地时区边界一致);CLI 读取 `<data-dir>/config.json` 的 `cost` 配置(+ `--period` 覆盖),账本 `<data-dir>/costs/ledger.jsonl`
- 退出码:gate pass 0 / fail 1;参数错误 2;report 0
- 现有 `HiveHarnessEval` 的 pass-rate / pass^k CI 门禁继续独立;成本门禁可与其组合

## 验证

新增 4 个测试(`ObservabilityTests`):

- OTLP 结构:resource/scope、确定性 trace/span id(32/16 hex)、root/children 数量与父子关系、状态码(completed/failed/tool.ok/approval/error)、gen_ai tokens/model、cost 属性、diagnostic/cost 属性
- 脱敏/JSONL:OTLP 序列化与 JSONL 不出现明显假 Key、包含 `[REDACTED]`;行数=1+事件数;header/event 字段
- CostGate:全部阈值通过/三阈值失败/边界/空记录/无阈值
- OTLP 文件写出/读取

CLI smoke(临时 data-dir + 隔离 keychain,本地回退无真实模型调用):

```text
hive run --mode chat --thread obs-thread --message "你好" --json → run_id
hive trace export --run <id> --out trace.json --json → spans 正确, trace_id 32 hex, 3526 chars
hive trace export --run <id> --format jsonl --out trace.jsonl → header + event 行
hive trace list → 1 run
hive cost report --json → 周期报表(空账本)
hive cost gate --max-spent-usd 1 --max-unpriced 3 --json → passed true, exit 0
```

全量:`390 tests in 78 suites passed`。

## 已知限制 / 后续

- **不自动推送** OTLP/HTTP、无 collector URL/认证/批量发送;无 UI「导出 trace」按钮(CLI 优先);无 trace 查询/UI viewer
- Trace 粒度为 RunRecord 事件级;没有 LLM prompt/response 全文、没有工具参数全文、没有跨 run 的 parent trace;团队多 agent 的 run 可逐个导出
- 事件 detail 脱敏为启发式,不保证覆盖所有敏感格式;仍应避免在工具输出中打印真实密钥
- `started`/`finished` 仅体现在根 span 时间/状态;`question/answer` 等为通用子 span
- 成本门禁依赖已启用 `cost.enabled` 的账本记录;否则记录为空(通过,但无保护意义);未定价模型按 $0 计,可用 `--max-unpriced` 强制暴露
- 仍未实现自动模型切换/降级、OTel metrics/logs;本项完成 trace + cost CI 门禁
