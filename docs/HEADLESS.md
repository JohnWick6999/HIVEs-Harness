# CLI / Headless / IDE 桥（N9）

> 实现：`Sources/HiveHarnessCLI/main.swift`、`Sources/HiveHarnessCore/CLI/Headless.swift`、`HeadlessServer.swift`
> 测试：`Tests/HiveHarnessCoreTests/HeadlessTests.swift`
> 路线图：M2 / N9

## 命令

```bash
swift build                       # 生成 .build/debug/hive 与 .build/debug/HiveHarness
.build/debug/hive version
.build/debug/hive run  --workspace . --message "总结仓库状态" --json
.build/debug/hive serve --workspace . --mode chat --port 8787
```

### `hive run`（单轮 headless）

| 选项 | 说明 |
|---|---|
| `--workspace PATH` | 工作区根(默认当前目录);必须存在 |
| `--message TEXT` | 用户消息;省略时从 stdin 读取(管道);TTY 下必须给 `--message` |
| `--mode chat\|sandbox` | chat=只读; sandbox=受控工作区(默认) |
| `--persona ID` / `--thread ID` | 人格与线程(默认 `cli_<uuid>`) |
| `--max-rounds N` | 覆盖 `maxRounds` 1...40 |
| `--approval deny\|prompt` | 默认 deny;prompt 仅在 TTY 中逐次询问 |
| `--json` | 只输出一个最终 JSON outcome |
| `--jsonl` | NDJSON 事件流,最后一条 `type=outcome` |
| `--data-dir PATH` | config.json / agent.db 目录(默认 `~/Library/Application Support/HiveHarness`) |
| `--keychain-service NAME` | Keychain service(默认 `com.hiveharness.app`;测试隔离用) |

- **默认 sandbox**:可写工作区;`run_command` 走 `.hive/policy.json` + Seatbelt + 默认禁网;审批类工具非交互一律拒绝
- **`--mode chat`**:`gatewayReadOnlyTools`(read/list/glob/grep/read_pdf/search_memory/list_skills/run_skill/repo_map/symbol_search);不写文件、不跑命令、不暴露写记忆/计划工具、不启子代理(会话记录/自动记忆待审条目仍按 AgentLoop 既有行为写入本地 DB)
- **`--mode full` 被拒绝**:headless 无 UI 审批,不能安全执行 full 外部写入/命令;请用 HIVE App
- 复用 AgentLoop / 运行台账(SQLite `agent.db`) / 项目规则 / repo map / 自动诊断 / checkpoints(sandbox) / hooks(若用户全局启用)
- `hive run` 默认不启用自动审批;`--approval prompt` 在终端展示 `ApprovalRequest`(含 forcePrompt/taint 标记),`y`=once,`a`=always,其他=拒绝
- 默认 thread 随机;传 `--thread` 可续用同一会话

### JSON / JSONL

最终 outcome(`--json`,以及 JSONL 最后一行):

```json
{
  "type": "outcome",
  "ok": true,
  "reply": "…",
  "persona": "assistant",
  "thread_id": "cli_…",
  "run_id": "…",
  "mode": "sandbox",
  "engine": "tool-loop",
  "active_model": "deepseek-chat",
  "model_calls": 2,
  "usage": {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "cached_tokens": 0, "estimated": false},
  "last_usage": {"…": 0},
  "trace": [{"tool": "read_file", "arguments": "…", "result": "…", "files": [], "changes": []}]
}
```

JSONL 事件类型:

| type | 字段 |
|---|---|
| `chunk` | `delta` |
| `tool` | `tool`, `arguments`, `result` |
| `plan` | (无 payload;表示计划变更) |
| `context` | `estimated_tokens`, `has_bill` |
| `fallback` | `message`(无可用模型时的本地回退) |
| `limit` | `message`(达到轮次上限) |
| `finished` | `ok`, `reply`, `engine`, `active_model`, `model_calls`, `usage`, `trace` |
| `outcome` | 最终 outcome(含 `run_id`/`thread_id`/`mode`) |
| `error` | `message` |

- 失败时 `--json` 输出 `{"type":"outcome","ok":false,"error":"…"}` 到 stdout(并 stderr 报错);`--jsonl` 输出 `{"type":"error",...}`;退出码 1
- 参数错误退出码 2;成功 0

## `hive serve`（loopback HTTP bridge）

```bash
# 只读网关风格:默认 chat;可无 token(仅 127.0.0.1)
.build/debug/hive serve --workspace . --mode chat --port 8787

# 受控工作区执行:必须显式 token(≥16 字符),否则启动失败
HIVE_SERVE_TOKEN="$(openssl rand -hex 24)" \
  .build/debug/hive serve --workspace . --mode sandbox --port 8787
```

- 只监听 `127.0.0.1`;不打印 token(只提示来源/是否必需)
- `--port 0` 随机端口;启动输出实际 `http://127.0.0.1:<port>`
- `--token` 或环境变量 `HIVE_SERVE_TOKEN`;若提供 token,则 run/stream 必须带 `Authorization: Bearer <token>`
- **chat**:无 token 允许本机只读 loopback(便于 IDE/本地工具);若配置 token 则需鉴权
- **sandbox**:未配置 token 时所有 `/v1/run*` 返回 403;错误/缺失 token 返回 401;**非交互没有审批回调 → approval-gated 工具一律拒绝**
- `full` 模式拒绝启动;外部写入/full-only 工具在 serve 下不可用
- 每个请求独立 run;复用同一 `agent.db` 与 thread(按 `thread_id` 续会话)

### 端点

| 方法与路径 | 说明 |
|---|---|
| `GET /health` | 无鉴权;`{ok, service:"hive", version, mode, read_only, auth_required, workspace}`(只含工作区 basename) |
| `POST /v1/run` | body `{message, persona?, thread_id?, max_rounds?}` → outcome JSON;401/403 鉴权;400 参数;405 方法;500 错误 |
| `POST /v1/run/stream` | 同 body;`Content-Type: application/x-ndjson`;chunked NDJSON 事件流,最后 `type=outcome` |
| 其他 | 404 |

- 没有 CORS 头;无 Cookie;请求体上限由 HTTP 层约 1MB;`message` ≤50000 字符
- 客户端断开时 `AsyncThrowingStream` 的 onTermination 取消运行任务
- 现有 App 内 `LocalGateway`(OpenAI `/v1/chat/completions` 兼容)仍保留;`hive serve` 是 N9 的 JSON/NDJSON IDE 桥

## 安全边界

- **不提供 full 模式**:headless/HTTP 无 UI 审批;只提供 chat(只读)与 sandbox(工作区受控)
- chat 用 `gatewayReadOnlyTools`,与 App 网关只读白名单一致;不写工作区/不执行/不暴露写记忆或计划工具/不启子代理;会话记录与自动记忆待审条目仍写入本地 agent.db
- sandbox 下:工具可见性按 `WorkMode.sandbox`;外部执行(`shell`/`http_get`/browser/office 等)不可用;`run_command` 走 N1 策略+Seatbelt;写入仅工作区(工作区外需审批 → 非交互拒绝);Git push/PR 等需审批 → 拒绝
- serve sandbox 强制 Bearer token(≥16);loopback only;`/health` 无鉴权但只暴露 basename/mode
- 不记录/打印 token;token 不作为参数写入台账(env 更佳)
- `--json`/`--jsonl` 会输出 tool trace(arguments/result);`browser_interact` 的输入文本在 trace 中仍为原文(与 App 相同告警);不要把真实密钥放入工具参数
- `hive run` 使用当前配置的模型与 Keychain(默认 `com.hiveharness.app`);`--data-dir` 仅隔离 config/DB,不隔离 Keychain(除非同时改 `--keychain-service`)

## 验证

新增 5 个测试(`HeadlessTests`):

- HeadlessRunner chat:chunk/finished 事件、outcome JSON、run_id 落盘可 loadRun
- chat 只读:write_file 不可用、无文件产生
- sandbox:写入工作区 + 白名单 `echo` run_command 在 Seatbelt 成功;非白名单 `whoami` 非交互被拒
- ServeRouter + 真 HTTP:health 无鉴权;run 无 token 401、带 token 200;405/400/404;`/v1/run/stream` NDJSON 含 chunk/finished/outcome
- serve sandbox:无 token 403;错 token 401;正确 200;chat 无 token 只读可用

手工 smoke(使用临时 data-dir + 隔离 keychain service,无真实模型调用):

- `hive run --mode chat --message "你好" --json` → `ok:true`, `engine:"local-fallback"`, `run_id` 非空
- `printf 'hello stdin' | hive run ... --jsonl` → NDJSON + outcome 行
- `hive run --mode full` → 退出码 2,明确拒绝
- `hive serve --mode chat --port 0` → `/health` 200;`POST /v1/run` 返回 outcome + run_id
- `hive serve --mode sandbox` 无 token → 启动失败并提示

全量:`357 tests in 71 suites passed`(构建、secret scan 见提交前记录)。

## 已知限制 / 后续

- 无 OpenAI `/v1/chat/completions` 兼容(现有 App LocalGateway 提供);`hive serve` 为自有 JSON/NDJSON 接口
- 没有细粒度审批回调/审批队列(serve 非交互拒绝);需要交互审批用 App 或 `hive run --approval prompt`
- 没有 SSE、WebSocket、取消端点、`/v1/runs` 查询端点;没有并发限制器(每请求独立 SQLite 连接)
- `--jsonl` 的 `plan` 事件暂无计划 payload;`context` 事件为摘要
- 不提供 MCP/插件管理;CLI 使用默认内置人格(不支持自定义用户人格目录);不含自动 memory 写入?(`chat`/sandbox 仍按 AgentLoop 既有行为;chat 工具有限,自动记忆触发仍可能发生 — 见后续收紧)
- 下一项 N10 Eval 2.0 / 成本 Governor
