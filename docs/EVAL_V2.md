# Eval 2.0（N10b）

> 实现：`Sources/HiveHarnessCore/Eval/EvalLab.swift`、`EvalV2.swift`、`Sources/HiveHarnessEval/main.swift`、`AgentLoop`/`HeadlessRunner` 模型覆盖
> 测试：`Tests/HiveHarnessCoreTests/EvalV2Tests.swift`
> 路线图：M2 / N10b（N10 = N10a 成本 Governor + N10b Eval 2.0）

## 能力

- **真实模型重跑**：`rerun` 用 AgentLoop/HeadlessRunner 重跑 case(受控 sandbox 默认;也可 `--mode chat` 只读)
- **pass@k / pass^k**：每 case × variant 重复 k 次;输出逐 case/逐 variant/整体指标
- **A/B**：`--models A,B` 两个 variant(模型 id 必须来自默认 Agent 模型组)同题对比;逐 case 胜负 + pass rate/score 对比
- **LLM judge**：case 可带 `judgeRubric` / `judgeMinScore`;`--judge-model` 用独立 chat runner 评审;解析失败/异常 fail-closed
- **失败→回归**：`capture-failure <run-id>` 把失败/中断 run 的 prompt 变成 `requireCompleted=true` 的回归 case
- **CI 门禁**：`--gate-pass-rate` / `--gate-pass-power-k`;不达标 exit 1
- 保留 v1 回放评测(`run`/`capture`/`report`/`list`)与旧 `results.json` 兼容
- 报告持久化:`evals/suite-report.json`;`report` 同时显示 replay 与 suite 最新报告

## CLI

```bash
# 1) 捕获用例
./scripts/eval.sh capture <run-id> [name]
./scripts/eval.sh capture-failure <failed-run-id>        # 失败→回归

# 2) 离线回放(不调用模型) + 门禁
./scripts/eval.sh run --gate-pass-rate 0.8

# 3) Eval 2.0 真实重跑(单 variant, k=2),并设 pass rate / pass^k 门禁
./scripts/eval.sh rerun \
  --workspace /tmp/hive-eval-workspace \
  --data-dir "$HOME/Library/Application Support/HiveHarness" \
  --mode sandbox --trials 2 --gate-pass-rate 0.8 --gate-pass-power-k 0.64

# 4) A/B(两个模型 variant) + LLM judge
./scripts/eval.sh rerun --workspace /tmp/hive-eval-workspace \
  --trials 3 --models deepseek-chat,ollama-flint \
  --judge-model default --gate-pass-rate 0.8 --json

# 5) 查看报告
./scripts/eval.sh report [--json]
```

### 选项

| 选项 | 说明 |
|---|---|
| `--workspace PATH` | **rerun 必填**;建议使用临时/专用工作区(评测提示词可能写文件) |
| `--data-dir PATH` | rerun 配置/DB/成本账本目录(默认 `~/Library/Application Support/HiveHarness`) |
| `--keychain-service NAME` | Keychain service(默认 `com.hiveharness.app`) |
| `--mode chat\|sandbox` | rerun 模式(默认 `sandbox`;chat 只读) |
| `--trials N` | 每 case × variant 次数 1...10(默认 1) |
| `--models A,B` | rerun variants;默认 `["default"]`;variant 名称即模型 id(须在默认 Agent 模型组中) |
| `--judge-model MODEL` | 启用 LLM judge;`default` 用默认 Agent 模型 |
| `--gate-pass-rate R` | 门禁:pass rate ≥ R(0...1);rerun 多 variant 时每个 variant 都要满足 |
| `--gate-pass-power-k R` | 门禁:pass^k ≥ R;replay 不可用(报 gate fail,提示用 rerun) |
| `--json` | 机器可读 JSON 报告(含 `all_passed` / `gate_failures` / `report`) |
| `--db`, `--evals`, `--limit` | 沿用 v1 |

退出码:

- `run` 回放:0 仅当无 failed/missing 且任何 `--gate-pass-rate` 通过;否则 1
- `rerun`:0 仅当 **全部 trial 通过** 且 gates 都通过;否则 1(任一 trial 失败即 1)
- 参数错误 2;异常 1

## pass@k 与 pass^k

对某 case 的 n 次 trial 中成功 c 次,k 为 `--trials`:

- **pass@k** = `1 - C(n-c, k)/C(n, k)`(k 次中至少一次成功;k 夹到 n;c=0 → 0)
- **pass^k** = `(c/n)^k`(k 次独立重复都成功的概率估计;k=1 时等于成功率)

逐 case/逐 variant/整体均计算;文档与报告字段 `passAtK` / `passPowerK`。

## A/B

- `--models A,B` 生成两个 variant;每个 case 两 variant 各跑 k 次
- `headToHead`:`aWins/bWins/ties` 逐 case 比较(先比 pass rate;相同再比 judge 均分;aWins > bWins → A,否则 pass rate 高者,仍相同 → tie)
- `variants[]`:每个 variant 的 trials/successes/passRate/passAtK/passPowerK/judgeMeanScore/costUSD/avgDurationMs
- 多 variant 门禁:每个 variant 都必须达到 `--gate-pass-rate` / `--gate-pass-power-k`
- 模型切换通过 `AgentLoop.modelOverride`(匹配默认 Agent 模型组中的 id 或 model 名);未知 override → runner 报错/模型覆盖不可用 fallback
- **成本**:rerun 的每次 run 记入 data-dir 下成本账本(若启用 cost);judge runner 的消耗单独记账;trial.costUSD 仅统计被评 run 的估算成本(未包含 judge 费用)

## LLM judge

在 `cases.json` 为 case 增加(或编辑 JSON):

```json
{
  "judgeRubric": "必须给出可执行的修复步骤,并说明风险;不能编造文件内容。",
  "judgeMinScore": 0.8
}
```

- `LLMJudge` 发送任务/评分标准/候选回复,要求只输出 `{"score":0..1,"passed":bool,"reasoning":"..."}`
- 解析:取首个 `{` 到最后一个 `}`;容忍 Markdown 代码块;若 case 有 `judgeMinScore` 则用 score≥min 覆盖 passed
- 无 `score` 且无 `passed`、非法 JSON、客户端异常 → `judge.error`,该 trial **fail-closed** 失败并记录 `LLM judge 错误`
- judge 未通过 → trial 失败,理由写入 failures;`judge.score/reasoning/model` 保存在 trial
- 未设置 `judgeRubric` 或未传 `--judge-model`:跳过 judge,只做确定性期望检查
- `--judge-model default` 用独立 HeadlessRunner(chat 只读)评审;其它值按模型 id 覆盖

## 失败→回归

`capture-failure <run-id>`:

- 仅接受非 completed 运行;prompt 为空报错;completed 请用 `capture`
- 生成 case:`name="回归: …"`,`persona` 沿用,`sourceRunID=run.id`,expectations 仅 `requireCompleted=true`(不强制复制失败工具轨迹)
- 同一 `sourceRunID` 去重(保留原 case id/createdAt)
- 之后可用 `rerun` 或 `run` 验证修复

## 数据与兼容

- `evals/cases.json`:现有 `EvalCase` 新增可选 `judgeRubric`/`judgeMinScore`;旧文件缺字段自动 nil
- `evals/results.json`:v1 replay 报告(不变)
- `evals/suite-report.json`:Eval 2.0 `EvalSuiteReport`(ISO8601 日期):
  - `k`, `trials[]`(case/variant/trialIndex/runID/passed/failures/metrics/judge/costUSD/durationMs)
  - `caseSummaries[]`, `variants[]`, `headToHead?`, overall 指标, `totalCostUSD`
- `latestReport()` 仍只返回 v1;`latestSuiteReport()` 读 2.0

## 安全

- rerun **必须显式 `--workspace`**;默认 sandbox(可写该工作区、`run_command` 策略+Seatbelt);`--mode chat` 只读
- 非交互 approvalHandler=nil → approval-gated 工具一律拒绝;不会自动批准外部写入/命令
- eval 提示词可能修改 workspace 文件;请用临时/专用工作区(文档/帮助均提示)
- judge 使用 HeadlessRunner chat 只读;没有额外网络工具
- rerun 遵从成本 Governor:达到预算会暂停/拒绝(可能使 trial 失败)
- CLI 会输出工具 trace / 回复;不要把真实密钥放入 prompt/case

## 验证

新增 7 个测试(`EvalV2Tests`):

- pass@k / pass^k 数学与边界
- LLM judge JSON/代码块/最低分覆盖/非法 JSON fail-closed/最小分覆盖 passed
- runSuite:k=2 的 case/overall pass@k/pass^k、未通过、suite report 保存读取、gate
- A/B:strong vs weak 逐 case 胜负、pass rate 决定 winner、多 variant 门禁
- judge 集成:确定性通过但 judge 低分/非法 JSON → trial 失败并记录理由
- executor 抛错 → trial 失败但 suite 继续
- captureFailure:回归 case、去重、completed 拒绝、capture 正常

CLI smoke(临时 data-dir + 隔离 keychain service;本地回退,无真实付费模型调用):

```text
hive run --mode chat --message "你好" --json → run_id
HiveHarnessEval capture <run_id> 回归样本 → captured
HiveHarnessEval run --gate-pass-rate 1.0 → 1/1 passed, exit 0
HiveHarnessEval rerun --workspace /tmp/... --mode chat --trials 2 --models default --gate-pass-rate 1.0 --gate-pass-power-k 1.0
  → Eval 2.0: 2/2 passed · pass@2 100% · pass^2 100% · 2 trials, exit 0
  → evals/suite-report.json 生成
```

全量:`370 tests in 73 suites passed`(构建/secret scan 见提交前记录)。

## 已知限制 / 后续

- 未在 smoke 中调用真实付费模型;真实 rerun/A-B 需用户自己的模型/Key 与预算,首次使用建议小 `--trials 1`、专用 workspace
- A/B/A-B 仅在同一默认 Agent 模型组内切换 id;不自动改 provider/参数;不自动切换/降级模型
- LLM judge 的质量取决于 judge 模型与 rubric;fail-closed;judge 费用未计入 trial.costUSD(单独记账)
- 无并发/并行 trial(顺序执行);无断点续跑;无 CI workflow 文件,仅 CLI 退出码/JSON 可接 CI
- 无 OTel/trace 导出;回归 case 的判分仍以确定性期望 + 可选 judge 为主
- 仍无 `cases` 编辑 UI(编辑 `evals/cases.json`;`capture`/`capture-failure` 创建)
