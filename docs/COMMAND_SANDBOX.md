# 工作区命令沙箱与策略引擎（N1）

> 实现：`Sources/HiveHarnessCore/Tools/WorkspaceCommandPolicy.swift`、`RunCommandTool.swift`
> 测试：`WorkspaceCommandPolicyTests.swift`（+ mock live `WorkspaceCommandLiveTests.swift`）
> 对应路线图：M1 / N1（可信编码闭环）

## 为什么

此前 `shell` 只在 **完全控制** 模式可用，且是整个宿主机执行；默认 **sandbox** 模式不能跑 `swift test` / `npm test` 等测试。为了在不关闭安全边界的情况下形成编码闭环，新增了受控工具 **`run_command`**：

```text
模型/用户 → .hive/policy.json 判定 →（必要时审批）→ macOS Seatbelt 沙箱 → 结构化结果 → 运行台账
```

## 使用方式

默认 `sandbox` 模式即可调用 `run_command`；`shell` 仍只在完全控制模式可用（任意命令，走原来的审批）。
`run_command` 只接受**单一简单命令**，例如：

```bash
swift test --filter WorkspaceCommandPolicyTests
npm test
pnpm run build
git status
echo hello
```

**不支持** shell 管道/重定向/串联/命令替换：`;`、`&&`、`||`、`|`、`&`、`>`、`<`、反引号、`$(`、换行都会被拒绝；需要任意 shell 语义请切到完全控制模式用 `shell`。

## 策略文件：`.hive/policy.json`

放在工作区根目录；缺省字段回填默认值。文件存在但 JSON 无效/版本不支持时 **fail-closed**（拒绝运行并报错）。

```json
{
  "version": 1,
  "allowCommands": [
    "swift test",
    "swift build",
    "npm test",
    "pnpm run build",
    "git status",
    "git diff"
  ],
  "denyCommands": [
    "rm",
    "sudo",
    "curl",
    "git push"
  ],
  "allowNetwork": false,
  "defaultTimeoutSeconds": 60,
  "maxTimeoutSeconds": 300
}
```

- `allowCommands`：默认允许的测试/构建/只读检查命令；按「完整命令或前缀 + 空格」匹配，不做子串匹配（`echo` 不会匹配 `echoes`）。`swift test --filter X` 会被 `swift test` 命中。
- `denyCommands`：明确拒绝；**deny 优先于 allow**。默认包含删除/提权/网络/系统控制/发布/push/安装等高风险命令。
- 不在 allow/deny 的命令：**需要审批**（`ApprovalRequest.kind=.toolExecution`，subject=`run_command:<scope>`）；拒绝则不执行；10 分钟审批租约按 subject 复用。
- `allowNetwork`：默认 `false`；只有为 true 时 Seatbelt 才放行网络。
- `defaultTimeoutSeconds` / `maxTimeoutSeconds`：工具默认 60s，最大 300s；`timeout_seconds` 会被夹到 `maxTimeoutSeconds`。

默认允许列表：常见 `swift build/test/package`、`xcodebuild build/test`、npm/pnpm/yarn/bun、pytest、cargo、go、make、deno、dotnet 测试/构建，以及 `git status/diff/log/show/branch/rev-parse`、`ls/pwd/rg/grep/cat/head/tail/wc/file/echo/printf`。
默认拒绝列表：`rm/sudo/chmod/dd/...`、`curl/wget/ssh/scp/...`、`git push/commit/reset/checkout/merge/...`、`npm publish`、包安装命令、`brew` 等（完整见源码 `WorkspaceCommandPolicy.defaultDenyCommands`）。

示例文件：[policy.example.json](policy.example.json)。

## Seatbelt 沙箱边界

`/usr/bin/sandbox-exec`，默认 `(deny default)`，仅显式放行：

- **进程**：fork/exec、自身 signal
- **读**：允许读取工具链/系统/工作区所需文件；但对常见凭据路径做 `file-read*` + `file-read-metadata` 拒绝：
  - `~/.ssh`、`~/.aws`、`~/.gnupg`、`~/.dsh`、`~/.kube`、`~/.docker`、`~/.netrc`、`~/.git-credentials`、`~/.npmrc`、`~/.pypirc`、历史记录
  - `~/.config/gh`、`~/.config/gcloud`、`~/.local/share/keyrings`
  - `~/Library/Keychains`、`Cookies`、`Safari`、`Mail`、`Messages`
  - `~/Library/Application Support/HiveHarness`、`DeepSeek Harness`、Chrome/Code/Cursor 等
- **写**：仅工作区、`$TMPDIR`/`/private/tmp`、`~/Library/Caches`、`~/Library/Developer`、`~/.cache`、`/dev/null`
- **网络**：默认完全拒绝；`allowNetwork=true` 才 `(allow network*)`
- **环境变量**：不继承父进程；仅保留 `HOME`（指向沙箱可达 home）、`PATH`、`TMPDIR`、`USER/LOGNAME`、`LANG`、`TERM=dumb`、`NO_COLOR`、`PAGER`、`GIT_TERMINAL_PROMPT=0` 与可选 `DEVELOPER_DIR/SDKROOT/TOOLCHAINS`；`OPENAI_API_KEY` / `AWS_SECRET_ACCESS_KEY` 等不会进入子进程。
- **SwiftPM**：SwiftPM 会在子进程再套一层 Seatbelt 导致嵌套被系统拒绝；由于外层已经是我们的沙箱，`run_command` 会自动为 `swift test/build/package/run` 追加 `--disable-sandbox`（结果 header 标注 `SwiftPM inner sandbox disabled`）。原命令若已有该参数则不重复添加。

## 返回与审计

`RunCommandTool` 返回结构化文本：

```text
exit 0 · sandbox: seatbelt · network: denied · policy: default · 7152ms
--- stdout ---
...
--- stderr ---
...
```

- 非零退出/超时：`ToolResult.isError = true` → AgentLoop 运行事件 `tool.ok=false`
- 超时：`exit -1 (timeout after Ns)`，SIGTERM + SIGKILL（含进程组尝试）
- 白名单自动批准不产生 approval 事件；未知命令审批会由 AgentLoop 记录 `approval` 事件（title `run_command`，metadata `decision`/`subject`）
- stdout/stderr 各截断 32k，结果总长 48k；完整内容仍按工具消息进入会话/运行台账（台账展示前缀按既有规则）

## 验收证据（本轮）

- 策略：白名单前缀、deny 优先、元字符拒绝、未知命令审批、策略文件 fail-closed
- Seatbelt 实测：echo 正常、工作区读取正常、越界写被拒、`~/.ssh` 假文件读取被拒且不泄露内容、网络 curl 被拒
- 超时：`sleep 5` + timeout 1s 被终止并标记 timedOut
- 审批：拒绝/放行/白名单自动不审批；AgentLoop 审批事件与运行台账可见
- Live smoke：`HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests`
  - 临时 Swift 包在默认策略下 `swift test` → `exit 0`、`Executed 1 test, with 0 failures`、网络 denied、约 7.3s

## 已知限制 / 后续

- 仅 macOS Seatbelt；Linux/容器后端（Docker/VM）属 N5/后续
- 只支持单个简单命令；管道/重定向/串联未支持（需要时用 full shell 审批）
- 文件元数据探测（如 `test -e`）可能仍可见部分路径存在性；内容读取已拦截；N5 继续收紧
- `$TMPDIR`、`~/Library/Caches`、`~/Library/Developer`、`~/.cache` 可写是构建工具妥协；如工作区恰好位于 TMPDIR 内，同级临时路径可写（临时目录本身的可接受风险）
- `xcodebuild` 可能需要更多缓存/模拟器路径，按真实项目反馈调整白名单与 write 路径
- 策略文件本身来自工作区：恶意仓库可修改 allowCommands；deny 列表仍优先、Seatbelt 边界不依赖白名单内容；用户审阅 `.hive/policy.json` 是信任边界的一部分
